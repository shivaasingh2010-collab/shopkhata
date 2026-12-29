import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shopkhata/models/customer.dart';
import 'package:shopkhata/models/ledger_transaction.dart';
import 'package:shopkhata/models/shop_profile.dart';
import 'package:shopkhata/services/auth_service.dart';
import 'package:shopkhata/services/database_service.dart';
import 'package:shopkhata/services/supabase_sync_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _InMemoryRemoteGateway implements SyncRemoteGateway {
  final Map<String, ShopProfile> profilesByUser = {};
  final Map<String, Map<String, Customer>> customersByUser = {};
  final Map<String, Map<String, LedgerTransaction>> txsByUser = {};
  final Map<String, List<int>> uploadedPhotos = {};
  int fetchCount = 0;

  @override
  Future<String?> uploadBillPhoto({
    required String userId,
    required String transactionId,
    required String localFilePath,
  }) async {
    final file = File(localFilePath);
    if (!await file.exists()) return null;
    final storagePath = '$userId/$transactionId.jpg';
    uploadedPhotos[storagePath] = await file.readAsBytes();
    return storagePath;
  }

  @override
  Future<void> upsertShopProfile({
    required String userId,
    required ShopProfile profile,
  }) async {
    profilesByUser[userId] = profile;
  }

  @override
  Future<void> upsertCustomers({
    required String userId,
    required List<Customer> customers,
  }) async {
    final map = customersByUser.putIfAbsent(userId, () => {});
    for (final c in customers) {
      map[c.id] = c;
    }
  }

  @override
  Future<void> upsertTransactions({
    required String userId,
    required List<LedgerTransaction> transactions,
  }) async {
    final map = txsByUser.putIfAbsent(userId, () => {});
    for (final tx in transactions) {
      map[tx.id] = tx;
    }
  }

  @override
  Future<RemoteDelta> fetchDelta({
    required String userId,
    DateTime? since,
  }) async {
    fetchCount++;
    final profile = profilesByUser[userId];
    final filteredProfile =
        (profile != null && (since == null || profile.updatedAt.isAfter(since)))
            ? profile
            : null;

    final customers = (customersByUser[userId]?.values ?? const <Customer>[])
        .where((c) => since == null || c.updatedAt.isAfter(since))
        .toList();
    final txs = (txsByUser[userId]?.values ?? const <LedgerTransaction>[])
        .where((t) => since == null || t.updatedAt.isAfter(since))
        .toList();

    var maxUpdated = since?.toUtc() ?? DateTime.utc(2026, 12, 29, 0, 0);
    if (filteredProfile != null && filteredProfile.updatedAt.isAfter(maxUpdated)) {
      maxUpdated = filteredProfile.updatedAt;
    }
    for (final c in customers) {
      if (c.updatedAt.isAfter(maxUpdated)) maxUpdated = c.updatedAt;
    }
    for (final t in txs) {
      if (t.updatedAt.isAfter(maxUpdated)) maxUpdated = t.updatedAt;
    }

    return RemoteDelta(
      shopProfile: filteredProfile,
      customers: customers,
      transactions: txs,
      serverTimestamp: maxUpdated,
    );
  }
}

void main() {
  sqfliteFfiInit();

  late Directory tempDir;
  late _InMemoryRemoteGateway gateway;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('shopkhata_sync_test_');
    gateway = _InMemoryRemoteGateway();
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  DatabaseService openUserDb(String name, String userId) {
    return DatabaseService(
      factory: databaseFactoryFfi,
      dbPath: '${tempDir.path}/$name.db',
      backupDirPath: '${tempDir.path}/backups_$name',
      photosDirPath: '${tempDir.path}/photos_$name',
      userScopeId: userId,
    );
  }

  test('pushes profile, customers, transactions, and bill photo, then marks synced', () async {
    final dbA = openUserDb('user_a_device1', 'user-a');
    addTearDown(dbA.close);

    final now = DateTime.utc(2026, 12, 29, 10, 0);
    await dbA.saveShopProfile(
      ShopProfile(
        shopName: 'Sharma Kirana',
        ownerName: 'Rajesh',
        mobile: '9876543210',
        upiId: 'sharma@okaxis',
        createdAt: now,
        updatedAt: now,
      ),
    );
    await dbA.upsertCustomer(
      Customer(
        id: 'c1',
        name: 'Amit',
        phone: '9811111111',
        createdAt: now,
        updatedAt: now,
      ),
    );

    final photoSource = File('${tempDir.path}/bill.jpg');
    await photoSource.writeAsBytes([1, 2, 3, 4, 5]);
    final localPhoto = await dbA.persistBillPhoto(photoSource.path);
    await dbA.addTransaction(
      LedgerTransaction(
        id: 'tx1',
        customerId: 'c1',
        type: TransactionType.gave,
        amount: 900,
        billPhotoPath: localPhoto,
        createdAt: now,
        updatedAt: now,
      ),
    );

    final syncA = SupabaseSyncService(
      databaseService: dbA,
      remoteGateway: gateway,
      userId: 'user-a',
      checkOnline: () async => true,
    );

    final result = await syncA.syncNow();
    expect(result.isSuccess, isTrue);
    expect(result.pushedCount, 3);

    expect(gateway.profilesByUser['user-a']?.shopName, 'Sharma Kirana');
    expect(gateway.customersByUser['user-a']?['c1']?.name, 'Amit');
    expect(
      gateway.txsByUser['user-a']?['tx1']?.billPhotoPath,
      'user-a/tx1.jpg',
    );
    expect(gateway.uploadedPhotos['user-a/tx1.jpg'], [1, 2, 3, 4, 5]);

    final pendingAfter = await dbA.getPendingSyncData();
    expect(pendingAfter.isEmpty, isTrue);
    expect(await dbA.getLastPulledAt(), isNotNull);
  });

  test('pulls remote delta to second device and isolates per-user data', () async {
    final dbADevice1 = openUserDb('user_a_d1', 'user-a');
    final dbADevice2 = openUserDb('user_a_d2', 'user-a');
    final dbB = openUserDb('user_b', 'user-b');
    addTearDown(() async {
      await dbADevice1.close();
      await dbADevice2.close();
      await dbB.close();
    });

    final t1 = DateTime.utc(2026, 12, 29, 10, 0);
    await dbADevice1.upsertCustomer(
      Customer(
        id: 'c_shared',
        name: 'Mohan',
        phone: '9822222222',
        createdAt: t1,
        updatedAt: t1,
      ),
    );
    await dbADevice1.addTransaction(
      LedgerTransaction(
        id: 'tx_shared',
        customerId: 'c_shared',
        type: TransactionType.gave,
        amount: 1200,
        createdAt: t1,
        updatedAt: t1,
      ),
    );

    final syncA1 = SupabaseSyncService(
      databaseService: dbADevice1,
      remoteGateway: gateway,
      userId: 'user-a',
      checkOnline: () async => true,
    );
    final syncA2 = SupabaseSyncService(
      databaseService: dbADevice2,
      remoteGateway: gateway,
      userId: 'user-a',
      checkOnline: () async => true,
    );
    final syncB = SupabaseSyncService(
      databaseService: dbB,
      remoteGateway: gateway,
      userId: 'user-b',
      checkOnline: () async => true,
    );

    await syncA1.syncNow();

    final pullA2 = await syncA2.syncNow();
    expect(pullA2.isSuccess, isTrue);
    expect(pullA2.pulledCount, 2);
    final pulledCustomers = await dbADevice2.getCustomersWithBalances();
    expect(pulledCustomers, hasLength(1));
    expect(pulledCustomers.first.netBalance, 1200);

    // User B must not see any of User A's data.
    final pullB = await syncB.syncNow();
    expect(pullB.isSuccess, isTrue);
    expect(pullB.pulledCount, 0);
    expect(await dbB.getCustomersWithBalances(), isEmpty);

    // Soft-delete on device 1 propagates tombstone to device 2.
    await dbADevice1.deleteCustomer('c_shared');
    await syncA1.syncNow();
    await syncA2.syncNow();
    expect(await dbADevice2.getCustomersWithBalances(), isEmpty);
  });

  test('resolves conflicts with last-write-wins by updatedAt', () async {
    final db = openUserDb('conflict_db', 'user-a');
    addTearDown(db.close);

    final older = DateTime.utc(2026, 12, 29, 10, 0);
    final newer = DateTime.utc(2026, 12, 29, 11, 0);

    // Local has a newer unsynced edit.
    await db.upsertCustomer(
      Customer(
        id: 'c_conf',
        name: 'Local Newer Name',
        phone: '9833333333',
        createdAt: older,
        updatedAt: newer,
      ),
    );

    // Apply older remote delta directly -> local pending newer edit must win.
    await db.applyRemoteDelta(
      customers: [
        Customer(
          id: 'c_conf',
          name: 'Remote Older Name',
          phone: '9833333333',
          createdAt: older,
          updatedAt: older,
        ),
      ],
    );
    expect((await db.getCustomerById('c_conf'))!.name, 'Local Newer Name');

    // Apply even newer remote delta -> remote wins.
    final newest = DateTime.utc(2026, 12, 29, 12, 0);
    await db.applyRemoteDelta(
      customers: [
        Customer(
          id: 'c_conf',
          name: 'Remote Newest Name',
          phone: '9833333333',
          createdAt: older,
          updatedAt: newest,
        ),
      ],
    );
    expect((await db.getCustomerById('c_conf'))!.name, 'Remote Newest Name');
  });

  test('returns offline result without calling remote gateway when offline', () async {
    final db = openUserDb('offline_db', 'user-a');
    addTearDown(db.close);

    final sync = SupabaseSyncService(
      databaseService: db,
      remoteGateway: gateway,
      userId: 'user-a',
      checkOnline: () async => false,
    );

    final result = await sync.syncNow();
    expect(result.outcome, SyncOutcome.offline);
    expect(gateway.fetchCount, 0);
  });

  test('SupabaseConfig persists and loads from SharedPreferences and AuthService formats errors cleanly', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await SupabaseConfig.load(), isNull);

    const cfg = SupabaseConfig(
      url: 'https://xyzcompany.supabase.co',
      anonKey: 'test-anon-key',
    );
    expect(cfg.isValid, isTrue);
    await cfg.save();

    final loaded = await SupabaseConfig.load();
    expect(loaded, isNotNull);
    expect(loaded!.url, 'https://xyzcompany.supabase.co');
    expect(loaded.anonKey, 'test-anon-key');

    await SupabaseConfig.clearSaved();
    expect(await SupabaseConfig.load(), isNull);

    expect(
      AuthService.friendlyErrorMessage(
        const AuthException('Invalid login credentials'),
      ),
      'Incorrect email or password.',
    );
    expect(
      AuthService.friendlyErrorMessage(
        const SocketException('Failed host lookup'),
      ),
      contains('No internet connection'),
    );
  });
}
