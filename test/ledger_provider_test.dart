import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shopkhata/models/customer.dart';
import 'package:shopkhata/models/ledger_transaction.dart';
import 'package:shopkhata/models/shop_profile.dart';
import 'package:shopkhata/providers/ledger_provider.dart';
import 'package:shopkhata/services/auth_service.dart';
import 'package:shopkhata/services/database_service.dart';
import 'package:shopkhata/services/supabase_sync_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FakeAuthService extends AuthService {
  User? _user;
  bool _configured = true;
  SupabaseConfig? _savedConfig;
  final _authController = StreamController<AuthState>.broadcast();

  _FakeAuthService({User? initialUser}) : _user = initialUser;

  @override
  bool get isConfigured => _configured;

  @override
  SupabaseConfig? get config => _savedConfig;

  @override
  User? get currentUser => _user;

  @override
  Stream<AuthState> get authStateChanges => _authController.stream;

  @override
  Future<bool> initializeFromSavedConfig() async => _configured;

  @override
  Future<void> configureAndInitialize(String url, String anonKey) async {
    final cfg = SupabaseConfig(url: url, anonKey: anonKey);
    if (!cfg.isValid) {
      throw const AuthFailure('Invalid Supabase config');
    }
    _savedConfig = cfg;
    _configured = true;
  }

  @override
  Future<User?> signInWithEmail(String email, String password) async {
    final id = email.startsWith('userb') ? 'user-b' : 'user-a';
    _user = User(
      id: id,
      appMetadata: const {},
      userMetadata: const {},
      aud: 'authenticated',
      email: email,
      createdAt: DateTime.utc(2026, 12, 29).toIso8601String(),
    );
    return _user;
  }

  @override
  Future<User?> signUpWithEmail(String email, String password) async {
    return signInWithEmail(email, password);
  }

  @override
  Future<void> signOut() async {
    _user = null;
  }

  void dispose() {
    _authController.close();
  }
}

class _SpySyncService extends SupabaseSyncService {
  int syncCalls = 0;
  bool online;

  _SpySyncService({
    required super.databaseService,
    required super.userId,
    this.online = true,
  }) : super(
         remoteGateway: _NoopGateway(),
         checkOnline: () async => online,
       );

  @override
  Future<SyncResult> syncNow() async {
    syncCalls++;
    if (!online) {
      return const SyncResult(outcome: SyncOutcome.offline);
    }
    return const SyncResult(outcome: SyncOutcome.synced, pushedCount: 1);
  }
}

class _NoopGateway implements SyncRemoteGateway {
  @override
  Future<RemoteDelta> fetchDelta({required String userId, DateTime? since}) async =>
      RemoteDelta(serverTimestamp: DateTime.utc(2026, 12, 29));

  @override
  Future<String?> uploadBillPhoto({
    required String userId,
    required String transactionId,
    required String localFilePath,
  }) async => null;

  @override
  Future<void> upsertCustomers({
    required String userId,
    required List<Customer> customers,
  }) async {}

  @override
  Future<void> upsertShopProfile({
    required String userId,
    required ShopProfile profile,
  }) async {}

  @override
  Future<void> upsertTransactions({
    required String userId,
    required List<LedgerTransaction> transactions,
  }) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  late Directory tempDir;
  late DatabaseService dbService;
  late LedgerProvider provider;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('shopkhata_prov_test_');
    dbService = DatabaseService(
      factory: databaseFactoryFfi,
      dbPath: '${tempDir.path}/shopkhata.db',
      backupDirPath: '${tempDir.path}/backups',
      photosDirPath: '${tempDir.path}/bill_photos',
    );
    provider = LedgerProvider(
      databaseService: dbService,
      clock: () => DateTime(2026, 12, 29, 12, 0),
    );
    await provider.initialize();
  });

  tearDown(() async {
    await dbService.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('initializes without shop profile and sets hasShopProfile after save', () async {
    expect(provider.isInitialized, isTrue);
    expect(provider.hasShopProfile, isFalse);
    expect(provider.isLocked, isFalse);

    final now = DateTime.utc(2026, 12, 29);
    await provider.saveShopProfile(
      ShopProfile(
        shopName: 'Patel Stores',
        ownerName: 'Kishore Patel',
        mobile: '9876543210',
        upiId: 'patel@okicici',
        createdAt: now,
        updatedAt: now,
      ),
    );

    expect(provider.hasShopProfile, isTrue);
    expect(provider.shopProfile!.shopName, 'Patel Stores');
  });

  test('filters customers by chip and search query and updates dashboard summary', () async {
    final cOverdue = await provider.addOrUpdateCustomer(
      name: 'Ramesh Kirana',
      phone: '9811111111',
      creditLimit: 5000,
    );
    final cDueToday = await provider.addOrUpdateCustomer(
      name: 'Suresh Milk',
      phone: '9822222222',
    );
    final cSettled = await provider.addOrUpdateCustomer(
      name: 'Anita Boutique',
      phone: '9833333333',
    );
    final cPayable = await provider.addOrUpdateCustomer(
      name: 'Vikram Advance',
      phone: '9844444444',
    );

    final now = DateTime.utc(2026, 12, 29, 10, 0);
    await provider.addTransaction(
      LedgerTransaction(
        id: 't1',
        customerId: cOverdue.id,
        type: TransactionType.gave,
        amount: 2000,
        dueDate: DateTime(2026, 12, 25),
        createdAt: now,
        updatedAt: now,
      ),
    );
    await provider.addTransaction(
      LedgerTransaction(
        id: 't2',
        customerId: cDueToday.id,
        type: TransactionType.gave,
        amount: 750,
        dueDate: DateTime(2026, 12, 29),
        createdAt: now,
        updatedAt: now,
      ),
    );
    await provider.addTransaction(
      LedgerTransaction(
        id: 't3',
        customerId: cSettled.id,
        type: TransactionType.gave,
        amount: 500,
        createdAt: now,
        updatedAt: now,
      ),
    );
    await provider.addTransaction(
      LedgerTransaction(
        id: 't4',
        customerId: cSettled.id,
        type: TransactionType.got,
        amount: 500,
        createdAt: now.add(const Duration(minutes: 1)),
        updatedAt: now.add(const Duration(minutes: 1)),
      ),
    );
    await provider.addTransaction(
      LedgerTransaction(
        id: 't5',
        customerId: cPayable.id,
        type: TransactionType.got,
        amount: 400,
        createdAt: now,
        updatedAt: now,
      ),
    );

    expect(provider.summary.totalReceivable, 2750);
    expect(provider.summary.totalPayable, 400);
    expect(provider.summary.overdueCount, 1);
    expect(provider.summary.dueTodayCount, 1);

    provider.setFilter(CustomerFilter.overdue);
    expect(provider.filteredCustomers.map((c) => c.id), [cOverdue.id]);

    provider.setFilter(CustomerFilter.dueToday);
    expect(provider.filteredCustomers.map((c) => c.id), [cDueToday.id]);

    provider.setFilter(CustomerFilter.settled);
    expect(provider.filteredCustomers.map((c) => c.id), [cSettled.id]);

    provider.setFilter(CustomerFilter.all);
    provider.setSearchQuery('98222');
    expect(provider.filteredCustomers.map((c) => c.id), [cDueToday.id]);
  });

  test('isolates databases per user on signIn/signOut and restores User A data on re-login', () async {
    final auth = _FakeAuthService();
    addTearDown(auth.dispose);

    DatabaseService scopedFactory(String? userScopeId) {
      final fileName = userScopeId == null
          ? 'guest.db'
          : 'user_${DatabaseService.sanitizeUserScopeId(userScopeId)}.db';
      return DatabaseService(
        factory: databaseFactoryFfi,
        dbPath: '${tempDir.path}/$fileName',
        backupDirPath: '${tempDir.path}/backups_${userScopeId ?? 'guest'}',
        photosDirPath: '${tempDir.path}/photos_${userScopeId ?? 'guest'}',
        userScopeId: userScopeId,
      );
    }

    final scopedProvider = LedgerProvider(
      authService: auth,
      databaseFactory: scopedFactory,
      clock: () => DateTime(2026, 12, 29, 12, 0),
    );
    await scopedProvider.initialize();
    addTearDown(() async => scopedProvider.databaseService.close());

    // Sign in as User A and add customer + transaction
    await scopedProvider.signInWithEmail('usera@shop.in', 'secret123');
    expect(scopedProvider.isSignedIn, isTrue);
    expect(scopedProvider.currentUserId, 'user-a');

    final custA = await scopedProvider.addOrUpdateCustomer(
      name: 'User A Customer',
      phone: '9811111111',
    );
    final now = DateTime.utc(2026, 12, 29, 10, 0);
    await scopedProvider.addTransaction(
      LedgerTransaction(
        id: 'tx_a',
        customerId: custA.id,
        type: TransactionType.gave,
        amount: 1200,
        createdAt: now,
        updatedAt: now,
      ),
    );
    expect(scopedProvider.customers.length, 1);
    expect(scopedProvider.summary.totalReceivable, 1200);

    // Sign out and sign in as User B -> User A's data is completely invisible
    await scopedProvider.signOut();
    expect(scopedProvider.isSignedIn, isFalse);
    expect(scopedProvider.customers, isEmpty);

    await scopedProvider.signInWithEmail('userb@shop.in', 'secret123');
    expect(scopedProvider.currentUserId, 'user-b');
    expect(scopedProvider.customers, isEmpty);
    expect(scopedProvider.summary.totalReceivable, 0);

    await scopedProvider.addOrUpdateCustomer(
      name: 'User B Customer',
      phone: '9822222222',
    );
    expect(scopedProvider.customers.map((c) => c.name), ['User B Customer']);

    // Switch back to User A -> User A's data is restored intact
    await scopedProvider.signOut();
    await scopedProvider.signInWithEmail('usera@shop.in', 'secret123');
    expect(scopedProvider.customers.map((c) => c.name), ['User A Customer']);
    expect(scopedProvider.summary.totalReceivable, 1200);
  });

  test('detects guest data on sign-in and imports it into user-isolated DB', () async {
    final auth = _FakeAuthService();
    addTearDown(auth.dispose);

    DatabaseService scopedFactory(String? userScopeId) {
      final fileName = userScopeId == null
          ? 'guest.db'
          : 'user_${DatabaseService.sanitizeUserScopeId(userScopeId)}.db';
      return DatabaseService(
        factory: databaseFactoryFfi,
        dbPath: '${tempDir.path}/$fileName',
        backupDirPath: '${tempDir.path}/backups_${userScopeId ?? 'guest'}',
        photosDirPath: '${tempDir.path}/photos_${userScopeId ?? 'guest'}',
        userScopeId: userScopeId,
      );
    }

    final scopedProvider = LedgerProvider(
      authService: auth,
      databaseFactory: scopedFactory,
      clock: () => DateTime(2026, 12, 29, 12, 0),
    );
    await scopedProvider.initialize();
    addTearDown(() async => scopedProvider.databaseService.close());

    await scopedProvider.continueAsGuest();
    await scopedProvider.addOrUpdateCustomer(
      name: 'Guest Customer',
      phone: '9876543210',
    );

    await scopedProvider.signInWithEmail('usera@shop.in', 'secret123');
    expect(scopedProvider.canImportGuestData, isTrue);
    expect(scopedProvider.customers, isEmpty);

    await scopedProvider.importGuestDataToCurrentUser();
    expect(scopedProvider.canImportGuestData, isFalse);
    expect(scopedProvider.customers.map((c) => c.name), ['Guest Customer']);
  });

  test('triggers sync on sign-in, mutations, and connectivity regain', () async {
    final auth = _FakeAuthService(
      initialUser: User(
        id: 'user-a',
        appMetadata: const {},
        userMetadata: const {},
        aud: 'authenticated',
        email: 'usera@shop.in',
        createdAt: DateTime.utc(2026, 12, 29).toIso8601String(),
      ),
    );
    addTearDown(auth.dispose);

    final connectivityCtrl =
        StreamController<List<ConnectivityResult>>.broadcast();
    addTearDown(connectivityCtrl.close);

    final userDb = DatabaseService(
      factory: databaseFactoryFfi,
      dbPath: '${tempDir.path}/user_a_sync.db',
      backupDirPath: '${tempDir.path}/backups_a',
      photosDirPath: '${tempDir.path}/photos_a',
      userScopeId: 'user-a',
    );
    addTearDown(() async => userDb.close());

    final spySync = _SpySyncService(
      databaseService: userDb,
      userId: 'user-a',
    );

    final syncProvider = LedgerProvider(
      databaseService: userDb,
      authService: auth,
      syncService: spySync,
      databaseFactory: (_) => userDb,
      connectivityStream: connectivityCtrl.stream,
      clock: () => DateTime(2026, 12, 29, 12, 0),
    );

    await syncProvider.initialize();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(spySync.syncCalls, 1);

    await syncProvider.addOrUpdateCustomer(
      name: 'Synced Cust',
      phone: '9811111111',
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(spySync.syncCalls, 2);

    // Simulate going offline then regaining connectivity
    connectivityCtrl.add([ConnectivityResult.none]);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(syncProvider.isOnline, isFalse);

    connectivityCtrl.add([ConnectivityResult.wifi]);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(syncProvider.isOnline, isTrue);
    expect(spySync.syncCalls, 3);
  });
}
