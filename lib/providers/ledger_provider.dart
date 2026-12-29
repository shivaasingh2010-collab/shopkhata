import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:local_auth/local_auth.dart';
import 'package:share_plus/share_plus.dart';

import '../models/customer.dart';
import '../models/ledger_transaction.dart';
import '../models/shop_profile.dart';
import '../services/database_service.dart';
import '../utils/formatters.dart';

enum CustomerFilter { all, overdue, dueToday, settled }

class DeviceContactOption {
  final String name;
  final String phone;

  const DeviceContactOption({required this.name, required this.phone});
}

class LedgerProvider extends ChangeNotifier {
  final DatabaseService databaseService;
  final LocalAuthentication _localAuth;
  final DateTime Function() _clock;

  bool _isInitialized = false;
  bool _isLoading = false;
  bool _isLocked = false;
  bool _isBiometricAvailable = false;
  bool _isAuthenticating = false;

  ShopProfile? _shopProfile;
  List<Customer> _customers = const [];
  DashboardSummary _summary = DashboardSummary.empty;
  String _searchQuery = '';
  CustomerFilter _activeFilter = CustomerFilter.all;

  LedgerProvider({
    required this.databaseService,
    LocalAuthentication? localAuth,
    DateTime Function()? clock,
  }) : _localAuth = localAuth ?? LocalAuthentication(),
       _clock = clock ?? DateTime.now;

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
      _shopProfile = await databaseService.getShopProfile();
      await _reloadLedgerData();
      _isBiometricAvailable = await _checkDeviceAuthSupport();
      _isLocked = _shopProfile?.biometricLockEnabled ?? false;
      _isInitialized = true;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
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
    _customers = await databaseService.getCustomersWithBalances(asOfDate: now);
    _summary = await databaseService.getDashboardSummary(asOfDate: now);
  }

  Future<void> refresh() async {
    _shopProfile = await databaseService.getShopProfile();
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
    await databaseService.saveShopProfile(profile);
    _shopProfile = profile;
    notifyListeners();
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
    await databaseService.saveShopProfile(updated);
    _shopProfile = updated;
    if (!enabled) {
      _isLocked = false;
    }
    notifyListeners();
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
    await databaseService.upsertCustomer(record);
    await _reloadLedgerData();
    notifyListeners();
    return findCustomerInMemory(customerId) ?? record;
  }

  Future<void> deleteCustomer(String customerId) async {
    await databaseService.deleteCustomer(customerId);
    await _reloadLedgerData();
    notifyListeners();
  }

  Future<List<LedgerTransactionWithRunningBalance>> getCustomerLedger(
    String customerId,
  ) {
    return databaseService.getChronologicalLedger(customerId);
  }

  Future<Customer?> getCustomerById(String customerId) {
    return databaseService.getCustomerById(customerId, asOfDate: _clock());
  }

  CreditLimitCheckResult previewCreditLimit(
    Customer customer,
    int additionalGaveAmount,
  ) {
    return databaseService.checkCreditLimit(customer, additionalGaveAmount);
  }

  Future<void> addTransaction(LedgerTransaction tx) async {
    await databaseService.addTransaction(tx);
    await _reloadLedgerData();
    notifyListeners();
  }

  Future<void> deleteTransaction(String txId) async {
    await databaseService.deleteTransaction(txId);
    await _reloadLedgerData();
    notifyListeners();
  }

  Future<String> persistBillPhoto(String sourcePath) {
    return databaseService.persistBillPhoto(sourcePath);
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
