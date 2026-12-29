import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:local_auth/local_auth.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/customer.dart';
import '../models/ledger_transaction.dart';
import '../models/shop_profile.dart';
import '../services/auth_service.dart';
import '../services/database_service.dart';
import '../services/supabase_sync_service.dart';
import '../utils/formatters.dart';

enum CustomerFilter { all, overdue, dueToday, settled }

class DeviceContactOption {
  final String name;
  final String phone;

  const DeviceContactOption({required this.name, required this.phone});
}

class LedgerProvider extends ChangeNotifier {
  final AuthService _authService;
  final SupabaseSyncService? _syncServiceOverride;
  final DatabaseService Function(String? userScopeId) _databaseFactory;
  final LocalAuthentication _localAuth;
  final DateTime Function() _clock;
  final Stream<List<ConnectivityResult>>? _connectivityStreamOverride;

  DatabaseService _databaseService;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  StreamSubscription<AuthState>? _authSub;

  bool _isInitialized = false;
  bool _isLoading = false;
  bool _isLocked = false;
  bool _isBiometricAvailable = false;
  bool _isAuthenticating = false;
  bool _isGuestMode = false;
  bool _explicitlySignedOut = false;
  bool _isSyncing = false;
  bool _isOnline = true;
  bool _canImportGuestData = false;
  DateTime? _lastSyncTime;
  String? _lastSyncError;

  ShopProfile? _shopProfile;
  List<Customer> _customers = const [];
  DashboardSummary _summary = DashboardSummary.empty;
  String _searchQuery = '';
  CustomerFilter _activeFilter = CustomerFilter.all;

  LedgerProvider({
    DatabaseService? databaseService,
    AuthService? authService,
    SupabaseSyncService? syncService,
    DatabaseService Function(String? userScopeId)? databaseFactory,
    LocalAuthentication? localAuth,
    DateTime Function()? clock,
    Stream<List<ConnectivityResult>>? connectivityStream,
  }) : _authService = authService ?? AuthService(),
       _syncServiceOverride = syncService,
       _databaseFactory =
           databaseFactory ?? ((scopeId) => DatabaseService(userScopeId: scopeId)),
       _databaseService =
           databaseService ??
           (databaseFactory != null
               ? databaseFactory(null)
               : DatabaseService()),
       _localAuth = localAuth ?? LocalAuthentication(),
       _clock = clock ?? DateTime.now,
       _connectivityStreamOverride = connectivityStream;

  DatabaseService get databaseService => _databaseService;
  bool get isInitialized => _isInitialized;
  bool get isLoading => _isLoading;
  bool get isLocked => _isLocked;
  bool get isBiometricAvailable => _isBiometricAvailable;
  bool get isAuthenticating => _isAuthenticating;
  bool get hasShopProfile => _shopProfile != null;
  ShopProfile? get shopProfile => _shopProfile;
  List<Customer> get customers => List.unmodifiable(_customers);
  DashboardSummary get summary => _summary;
  String get searchQuery => _searchQuery;
  CustomerFilter get activeFilter => _activeFilter;

  bool get isSignedIn => _authService.isSignedIn;
  bool get isGuestMode => _isGuestMode;
  String? get currentUserEmail => _authService.currentUser?.email;
  String? get currentUserId => _authService.currentUser?.id;
  bool get isSupabaseConfigured => _authService.isConfigured;
  SupabaseConfig? get supabaseConfig => _authService.config;
  bool get isSyncing => _isSyncing;
  bool get isOnline => _isOnline;
  DateTime? get lastSyncTime => _lastSyncTime;
  String? get lastSyncError => _lastSyncError;
  bool get canImportGuestData => _canImportGuestData;
  bool get shouldShowAuthScreen =>
      !isSignedIn &&
      !_isGuestMode &&
      (_explicitlySignedOut || !hasShopProfile);

  List<Customer> get filteredCustomers {
    final query = _searchQuery.trim().toLowerCase();
    final queryDigits = query.replaceAll(RegExp(r'\D'), '');

    return _customers.where((customer) {
      final matchesFilter = switch (_activeFilter) {
        CustomerFilter.all => true,
        CustomerFilter.overdue => customer.dueStatus == DueStatus.overdue,
        CustomerFilter.dueToday => customer.dueStatus == DueStatus.dueToday,
        CustomerFilter.settled => customer.dueStatus == DueStatus.settled,
      };
      if (!matchesFilter) return false;
      if (query.isEmpty) return true;

      final matchesName = customer.name.toLowerCase().contains(query);
      final phoneDigits = customer.phone.replaceAll(RegExp(r'\D'), '');
      final matchesPhone =
          customer.phone.toLowerCase().contains(query) ||
          (queryDigits.isNotEmpty && phoneDigits.contains(queryDigits));
      return matchesName || matchesPhone;
    }).toList();
  }

  Future<void> initialize() async {
    _isLoading = true;
    try {
      try {
        await _authService.initializeFromSavedConfig();
      } catch (_) {
        // Offline or unconfigured Supabase should not block local startup.
      }

      final userId = currentUserId;
      if (userId != null) {
        _isGuestMode = false;
        _explicitlySignedOut = false;
        if (_databaseService.userScopeId != userId) {
          await _switchDatabase(userId);
        } else {
          _shopProfile = await _databaseService.getShopProfile();
          await _reloadLedgerData();
          _lastSyncTime = await _databaseService.getLastPulledAt();
        }
        await _refreshCanImportGuestData();
      } else {
        _shopProfile = await _databaseService.getShopProfile();
        await _reloadLedgerData();
        _lastSyncTime = await _databaseService.getLastPulledAt();
      }

      _isBiometricAvailable = await _checkDeviceAuthSupport();
      _isLocked = _shopProfile?.biometricLockEnabled ?? false;
      _isInitialized = true;
      await _listenToConnectivity();
      _listenToAuthChanges();
    } finally {
      _isLoading = false;
      notifyListeners();
    }

    if (isSignedIn) {
      _triggerBackgroundSync();
    }
  }

  Future<void> _listenToConnectivity() async {
    await _connectivitySub?.cancel();
    try {
      Stream<List<ConnectivityResult>>? stream = _connectivityStreamOverride;
      if (stream == null) {
        // Probe MethodChannel first so MissingPluginException in headless tests
        // is caught cleanly without triggering EventChannel Services errors.
        await Connectivity().checkConnectivity();
        stream = Connectivity().onConnectivityChanged;
      }
      _connectivitySub = stream.listen(
        (results) {
          final nowOnline = results.any((r) => r != ConnectivityResult.none);
          final regained = !_isOnline && nowOnline;
          if (_isOnline != nowOnline) {
            _isOnline = nowOnline;
            notifyListeners();
          }
          if (nowOnline && (regained || isSignedIn)) {
            _triggerBackgroundSync();
          }
        },
        onError: (_) {},
      );
    } catch (_) {
      // Connectivity plugin may be unavailable in headless unit/widget tests.
    }
  }

  void _listenToAuthChanges() {
    _authSub?.cancel();
    try {
      _authSub = _authService.authStateChanges.listen(
        (authState) async {
          final newUserId = authState.session?.user.id;
          if (newUserId != null && _databaseService.userScopeId != newUserId) {
            _isGuestMode = false;
            _explicitlySignedOut = false;
            await _switchDatabase(newUserId);
            await _refreshCanImportGuestData();
            notifyListeners();
            _triggerBackgroundSync();
          }
        },
        onError: (_) {},
      );
    } catch (_) {}
  }

  Future<void> _switchDatabase(String? userScopeId) async {
    if (_databaseService.userScopeId != userScopeId) {
      final previous = _databaseService;
      _databaseService = _databaseFactory(userScopeId);
      await previous.close();
    }
    _shopProfile = await _databaseService.getShopProfile();
    await _reloadLedgerData();
    _isLocked = _shopProfile?.biometricLockEnabled ?? false;
    _searchQuery = '';
    _activeFilter = CustomerFilter.all;
    _lastSyncTime = await _databaseService.getLastPulledAt();
    _lastSyncError = null;
  }

  Future<void> _refreshCanImportGuestData() async {
    final userId = currentUserId;
    if (userId == null) {
      _canImportGuestData = false;
      return;
    }
    final userHasData = await _databaseService.hasAnyUserData();
    if (userHasData) {
      _canImportGuestData = false;
      return;
    }
    final guestDb = _databaseFactory(null);
    try {
      _canImportGuestData = await guestDb.hasAnyUserData();
    } finally {
      await guestDb.close();
    }
  }

  Future<bool> hasPendingSyncChanges() async {
    if (!isSignedIn) return false;
    final pending = await _databaseService.getPendingSyncData();
    return !pending.isEmpty;
  }

  Future<void> continueAsGuest() async {
    _isGuestMode = true;
    _explicitlySignedOut = false;
    _canImportGuestData = false;
    await _switchDatabase(null);
    notifyListeners();
  }

  Future<void> configureSupabase(String url, String anonKey) async {
    await _authService.configureAndInitialize(url, anonKey);
    _listenToAuthChanges();
    notifyListeners();
  }

  Future<User?> signInWithEmail(String email, String password) async {
    final user = await _authService.signInWithEmail(email, password);
    final activeUserId = user?.id ?? currentUserId;
    if (activeUserId != null) {
      _isGuestMode = false;
      _explicitlySignedOut = false;
      await _switchDatabase(activeUserId);
      await _refreshCanImportGuestData();
      notifyListeners();
      _triggerBackgroundSync();
    }
    return user;
  }

  Future<User?> signUpWithEmail(String email, String password) async {
    final user = await _authService.signUpWithEmail(email, password);
    final activeUserId = currentUserId;
    if (activeUserId != null) {
      _isGuestMode = false;
      _explicitlySignedOut = false;
      await _switchDatabase(activeUserId);
      await _refreshCanImportGuestData();
      notifyListeners();
      _triggerBackgroundSync();
    }
    return user;
  }

  Future<void> sendPasswordReset(String email) {
    return _authService.sendPasswordReset(email);
  }

  Future<void> signOut() async {
    await _authService.signOut();
    _isGuestMode = false;
    _explicitlySignedOut = true;
    _canImportGuestData = false;
    _lastSyncError = null;
    await _switchDatabase(null);
    notifyListeners();
  }

  Future<void> importGuestDataToCurrentUser() async {
    final userId = currentUserId;
    if (userId == null) return;
    final guestDb = _databaseFactory(null);
    try {
      await _databaseService.importFromGuestDatabase(guestDb);
    } finally {
      await guestDb.close();
    }
    _canImportGuestData = false;
    _shopProfile = await _databaseService.getShopProfile();
    await _reloadLedgerData();
    notifyListeners();
    _triggerBackgroundSync();
  }

  SupabaseSyncService? _resolveSyncService(String userId) {
    if (_syncServiceOverride != null && _syncServiceOverride.userId == userId) {
      return _syncServiceOverride;
    }
    final client = _authService.client;
    if (client == null) return null;
    return SupabaseSyncService.fromClient(
      databaseService: _databaseService,
      client: client,
      userId: userId,
    );
  }

  Future<SyncResult> syncNow() async {
    if (_isSyncing) {
      return const SyncResult(outcome: SyncOutcome.skipped);
    }
    final userId = currentUserId;
    if (userId == null) {
      return const SyncResult(outcome: SyncOutcome.skipped);
    }
    final service = _resolveSyncService(userId);
    if (service == null) {
      return const SyncResult(outcome: SyncOutcome.skipped);
    }

    _isSyncing = true;
    _lastSyncError = null;
    notifyListeners();

    try {
      final result = await service.syncNow();
      switch (result.outcome) {
        case SyncOutcome.synced:
          _lastSyncTime = _clock().toUtc();
          _lastSyncError = null;
          _isOnline = true;
          if (result.pulledCount > 0) {
            _shopProfile = await _databaseService.getShopProfile();
            await _reloadLedgerData();
            await _refreshCanImportGuestData();
          }
        case SyncOutcome.offline:
          _isOnline = false;
        case SyncOutcome.failed:
          _lastSyncError = result.errorMessage ?? 'Sync failed';
        case SyncOutcome.skipped:
          break;
      }
      return result;
    } catch (e) {
      _lastSyncError = e.toString();
      return SyncResult(
        outcome: SyncOutcome.failed,
        errorMessage: _lastSyncError,
      );
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  void _triggerBackgroundSync() {
    if (!isSignedIn) return;
    final userId = currentUserId;
    if (userId == null) return;
    if (_resolveSyncService(userId) == null) return;
    unawaited(syncNow());
  }

  @override
  void dispose() {
    _connectivitySub?.cancel();
    _authSub?.cancel();
    super.dispose();
  }

  Future<bool> _checkDeviceAuthSupport() async {
    try {
      final supported = await _localAuth.isDeviceSupported();
      final biometrics = await _localAuth.canCheckBiometrics;
      return supported || biometrics;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<void> _reloadLedgerData() async {
    final now = _clock();
    _customers = await _databaseService.getCustomersWithBalances(asOfDate: now);
    _summary = await _databaseService.getDashboardSummary(asOfDate: now);
  }

  Future<void> refresh() async {
    _shopProfile = await _databaseService.getShopProfile();
    await _reloadLedgerData();
    notifyListeners();
  }

  Future<bool> authenticateAppLock() async {
    if (_isAuthenticating) return false;
    _isAuthenticating = true;
    notifyListeners();
    try {
      final authenticated = await _localAuth.authenticate(
        localizedReason: 'Unlock ShopKhata Udhar Ledger',
        biometricOnly: false,
        persistAcrossBackgrounding: true,
      );
      if (authenticated) {
        _isLocked = false;
      }
      return authenticated;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    } finally {
      _isAuthenticating = false;
      notifyListeners();
    }
  }

  void lockIfEnabled() {
    if (_shopProfile?.biometricLockEnabled == true && !_isAuthenticating) {
      _isLocked = true;
      notifyListeners();
    }
  }

  Future<void> saveShopProfile(ShopProfile profile) async {
    await _databaseService.saveShopProfile(profile);
    _shopProfile = profile;
    notifyListeners();
    _triggerBackgroundSync();
  }

  Future<bool> toggleBiometricLock(bool enabled) async {
    final current = _shopProfile;
    if (current == null) return false;

    if (enabled) {
      final supported = await _checkDeviceAuthSupport();
      _isBiometricAvailable = supported;
      if (!supported) {
        notifyListeners();
        throw StateError(
          'No fingerprint, face lock, or device PIN is configured on this phone.',
        );
      }
      final verified = await _localAuth.authenticate(
        localizedReason: 'Confirm fingerprint or device PIN to enable App Lock',
        biometricOnly: false,
        persistAcrossBackgrounding: true,
      );
      if (!verified) {
        return false;
      }
    }

    final updated = current.copyWith(
      biometricLockEnabled: enabled,
      updatedAt: _clock().toUtc(),
    );
    await _databaseService.saveShopProfile(updated);
    _shopProfile = updated;
    if (!enabled) {
      _isLocked = false;
    }
    notifyListeners();
    _triggerBackgroundSync();
    return true;
  }

  void setSearchQuery(String query) {
    if (_searchQuery == query) return;
    _searchQuery = query;
    notifyListeners();
  }

  void setFilter(CustomerFilter filter) {
    if (_activeFilter == filter) return;
    _activeFilter = filter;
    notifyListeners();
  }

  Customer? findCustomerInMemory(String customerId) {
    for (final c in _customers) {
      if (c.id == customerId) return c;
    }
    return null;
  }

  Future<Customer> addOrUpdateCustomer({
    String? id,
    required String name,
    required String phone,
    int? creditLimit,
  }) async {
    final now = _clock().toUtc();
    final existing = id == null ? null : findCustomerInMemory(id);
    final customerId = id ?? AppFormatters.generateId('cust');
    final record = Customer(
      id: customerId,
      name: name.trim(),
      phone: phone.trim(),
      creditLimit: (creditLimit != null && creditLimit > 0) ? creditLimit : null,
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    );
    await _databaseService.upsertCustomer(record);
    await _reloadLedgerData();
    notifyListeners();
    _triggerBackgroundSync();
    return findCustomerInMemory(customerId) ?? record;
  }

  Future<void> deleteCustomer(String customerId) async {
    await _databaseService.deleteCustomer(customerId);
    await _reloadLedgerData();
    notifyListeners();
    _triggerBackgroundSync();
  }

  Future<List<LedgerTransactionWithRunningBalance>> getCustomerLedger(
    String customerId,
  ) {
    return _databaseService.getChronologicalLedger(customerId);
  }

  Future<Customer?> getCustomerById(String customerId) {
    return databaseService.getCustomerById(customerId, asOfDate: _clock());
  }

  CreditLimitCheckResult previewCreditLimit(
    Customer customer,
    int additionalGaveAmount,
  ) {
    return _databaseService.checkCreditLimit(customer, additionalGaveAmount);
  }

  Future<void> addTransaction(LedgerTransaction tx) async {
    await _databaseService.addTransaction(tx);
    await _reloadLedgerData();
    notifyListeners();
    _triggerBackgroundSync();
  }

  Future<void> deleteTransaction(String txId) async {
    await _databaseService.deleteTransaction(txId);
    await _reloadLedgerData();
    notifyListeners();
    _triggerBackgroundSync();
  }

  Future<String> persistBillPhoto(String sourcePath) {
    return _databaseService.persistBillPhoto(sourcePath);
  }

  Future<List<DeviceContactOption>> loadDeviceContacts() async {
    final status = await FlutterContacts.permissions.request(
      PermissionType.read,
    );
    if (status != PermissionStatus.granted &&
        status != PermissionStatus.limited) {
      throw StateError('Contacts permission denied.');
    }

    final contacts = await FlutterContacts.getAll(
      properties: {ContactProperty.phone},
    );

    final options = <DeviceContactOption>[];
    for (final contact in contacts) {
      if (contact.phones.isEmpty) continue;
      final name = (contact.displayName ?? '').trim();
      if (name.isEmpty) continue;
      final primaryPhone = contact.phones.firstWhere(
        (p) => p.isPrimary == true,
        orElse: () => contact.phones.first,
      );
      final number = primaryPhone.number.trim();
      if (number.isEmpty) continue;
      options.add(DeviceContactOption(name: name, phone: number));
    }
    options.sort(
      (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
    );
    return options;
  }

  Future<String> exportBackupJson() => databaseService.exportBackupJson();

  Future<File> saveLocalBackup() => databaseService.saveLocalBackupFile();

  Future<File> saveAndShareBackup() async {
    final file = await databaseService.saveLocalBackupFile();
    await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile(
            file.path,
            mimeType: 'application/json',
            name: file.uri.pathSegments.last,
          ),
        ],
        subject: 'ShopKhata Ledger Backup',
        text:
            'ShopKhata offline backup exported on ${AppFormatters.formatDate(DateTime.now())}.',
      ),
    );
    return file;
  }

  Future<List<File>> listLocalBackups() => databaseService.listLocalBackupFiles();

  Future<void> restoreBackupJson(String jsonString) async {
    await databaseService.restoreBackupJson(jsonString);
    _shopProfile = await databaseService.getShopProfile();
    await _reloadLedgerData();
    _isLocked = false;
    notifyListeners();
  }
}
