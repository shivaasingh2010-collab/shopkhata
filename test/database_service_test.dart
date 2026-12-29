import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shopkhata/models/customer.dart';
import 'package:shopkhata/models/ledger_transaction.dart';
import 'package:shopkhata/models/shop_profile.dart';
import 'package:shopkhata/services/database_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  late Directory tempDir;
  late DatabaseService dbService;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('shopkhata_db_test_');
    dbService = DatabaseService(
      factory: databaseFactoryFfi,
      dbPath: '${tempDir.path}/shopkhata.db',
      backupDirPath: '${tempDir.path}/backups',
      photosDirPath: '${tempDir.path}/bill_photos',
    );
  });

  tearDown(() async {
    await dbService.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('saves and retrieves shop profile', () async {
    expect(await dbService.getShopProfile(), isNull);
    final now = DateTime.utc(2026, 12, 29, 9, 0);
    final profile = ShopProfile(
      shopName: 'Gupta General Store',
      ownerName: 'Manoj Gupta',
      mobile: '9876543210',
      upiId: 'gupta@ybl',
      biometricLockEnabled: true,
      createdAt: now,
      updatedAt: now,
    );
    await dbService.saveShopProfile(profile);

    final loaded = await dbService.getShopProfile();
    expect(loaded, isNotNull);
    expect(loaded!.shopName, 'Gupta General Store');
    expect(loaded.upiId, 'gupta@ybl');
    expect(loaded.biometricLockEnabled, isTrue);
  });

  test('computes chronological running balance accurately', () async {
    final now = DateTime.utc(2026, 12, 29, 9, 0);
    await dbService.upsertCustomer(
      Customer(
        id: 'c1',
        name: 'Ramesh Kumar',
        phone: '9811111111',
        createdAt: now,
        updatedAt: now,
      ),
    );

    await dbService.addTransaction(
      LedgerTransaction(
        id: 't1',
        customerId: 'c1',
        type: TransactionType.gave,
        amount: 1000,
        description: 'Flour',
        createdAt: now,
        updatedAt: now,
      ),
    );
    await dbService.addTransaction(
      LedgerTransaction(
        id: 't2',
        customerId: 'c1',
        type: TransactionType.gave,
        amount: 500,
        description: 'Oil',
        createdAt: now.add(const Duration(minutes: 5)),
        updatedAt: now.add(const Duration(minutes: 5)),
      ),
    );
    await dbService.addTransaction(
      LedgerTransaction(
        id: 't3',
        customerId: 'c1',
        type: TransactionType.got,
        amount: 700,
        description: 'UPI part payment',
        paymentMode: PaymentMode.upi,
        createdAt: now.add(const Duration(minutes: 10)),
        updatedAt: now.add(const Duration(minutes: 10)),
      ),
    );

    final ledger = await dbService.getChronologicalLedger('c1');
    expect(ledger.map((e) => e.runningBalance).toList(), [1000, 1500, 800]);

    final customer = await dbService.getCustomerById('c1');
    expect(customer!.netBalance, 800);
    expect(customer.totalGave, 1500);
    expect(customer.totalGot, 700);
  });

  test('FIFO settlement clears old overdue item when partial payment covers it', () async {
    final now = DateTime.utc(2026, 12, 29, 9, 0);
    await dbService.upsertCustomer(
      Customer(
        id: 'c_fifo',
        name: 'Suresh',
        phone: '9822222222',
        createdAt: now,
        updatedAt: now,
      ),
    );

    await dbService.addTransaction(
      LedgerTransaction(
        id: 't1',
        customerId: 'c_fifo',
        type: TransactionType.gave,
        amount: 500,
        dueDate: DateTime(2026, 12, 20),
        createdAt: now.subtract(const Duration(days: 10)),
        updatedAt: now.subtract(const Duration(days: 10)),
      ),
    );
    await dbService.addTransaction(
      LedgerTransaction(
        id: 't2',
        customerId: 'c_fifo',
        type: TransactionType.gave,
        amount: 300,
        dueDate: DateTime(2027, 1, 5),
        createdAt: now.subtract(const Duration(days: 2)),
        updatedAt: now.subtract(const Duration(days: 2)),
      ),
    );
    await dbService.addTransaction(
      LedgerTransaction(
        id: 't3',
        customerId: 'c_fifo',
        type: TransactionType.got,
        amount: 500,
        createdAt: now,
        updatedAt: now,
      ),
    );

    final asOf = DateTime(2026, 12, 29);
    final customer = await dbService.getCustomerById('c_fifo', asOfDate: asOf);
    expect(customer!.netBalance, 300);
    expect(customer.dueStatus, DueStatus.open);
    expect(customer.nextDueDate, DateTime(2027, 1, 5));

    final summary = await dbService.getDashboardSummary(asOfDate: asOf);
    expect(summary.overdueCount, 0);
  });

  test('tracks dueToday and payable sign convention on dashboard summary', () async {
    final now = DateTime.utc(2026, 12, 29, 9, 0);
    final asOf = DateTime(2026, 12, 29);

    await dbService.upsertCustomer(
      Customer(
        id: 'c_due',
        name: 'Due Customer',
        phone: '9833333333',
        createdAt: now,
        updatedAt: now,
      ),
    );
    await dbService.addTransaction(
      LedgerTransaction(
        id: 'td1',
        customerId: 'c_due',
        type: TransactionType.gave,
        amount: 1200,
        dueDate: DateTime(2026, 12, 29),
        createdAt: now,
        updatedAt: now,
      ),
    );

    await dbService.upsertCustomer(
      Customer(
        id: 'c_adv',
        name: 'Advance Customer',
        phone: '9844444444',
        createdAt: now,
        updatedAt: now,
      ),
    );
    await dbService.addTransaction(
      LedgerTransaction(
        id: 'ta1',
        customerId: 'c_adv',
        type: TransactionType.got,
        amount: 350,
        createdAt: now,
        updatedAt: now,
      ),
    );

    final dueCustomer = await dbService.getCustomerById('c_due', asOfDate: asOf);
    final advCustomer = await dbService.getCustomerById('c_adv', asOfDate: asOf);
    expect(dueCustomer!.dueStatus, DueStatus.dueToday);
    expect(advCustomer!.netBalance, -350);
    expect(advCustomer.dueStatus, DueStatus.payable);

    final summary = await dbService.getDashboardSummary(asOfDate: asOf);
    expect(summary.totalReceivable, 1200);
    expect(summary.totalPayable, 350);
    expect(summary.dueTodayCount, 1);
    expect(summary.overdueCount, 0);
  });

  test('checkCreditLimit flags approaching (>=75%) and exceeded (>100%)', () {
    final now = DateTime.utc(2026, 12, 29);
    final customer = Customer(
      id: 'c_lim',
      name: 'Limit Test',
      phone: '9855555555',
      creditLimit: 1000,
      netBalance: 700,
      createdAt: now,
      updatedAt: now,
    );

    final ok = dbService.checkCreditLimit(customer, 40);
    expect(ok.level, CreditLimitLevel.withinLimit);

    final approaching = dbService.checkCreditLimit(customer, 100);
    expect(approaching.level, CreditLimitLevel.approaching);
    expect(approaching.projectedBalance, 800);

    final exceeded = dbService.checkCreditLimit(customer, 400);
    expect(exceeded.level, CreditLimitLevel.exceeded);
    expect(exceeded.projectedBalance, 1100);
    expect(exceeded.excessAmount, 100);
  });

  test('exports and restores JSON backup atomically and rolls back corrupt JSON', () async {
    final now = DateTime.utc(2026, 12, 29, 10, 0);
    await dbService.saveShopProfile(
      ShopProfile(
        shopName: 'Original Shop',
        ownerName: 'Owner',
        mobile: '9876543210',
        upiId: 'orig@upi',
        createdAt: now,
        updatedAt: now,
      ),
    );
    await dbService.upsertCustomer(
      Customer(
        id: 'c1',
        name: 'Kiran',
        phone: '9866666666',
        creditLimit: 2000,
        createdAt: now,
        updatedAt: now,
      ),
    );
    await dbService.addTransaction(
      LedgerTransaction(
        id: 't1',
        customerId: 'c1',
        type: TransactionType.gave,
        amount: 650,
        createdAt: now,
        updatedAt: now,
      ),
    );

    final backupJson = await dbService.exportBackupJson();
    final backupFile = await dbService.saveLocalBackupFile();
    expect(await backupFile.exists(), isTrue);
    expect(jsonDecode(backupJson)['schemaVersion'], 2);

    // Mutate DB after export
    await dbService.deleteCustomer('c1');
    expect(await dbService.getCustomersWithBalances(), isEmpty);

    // Invalid JSON must fail without wiping remaining shop profile
    await expectLater(
      dbService.restoreBackupJson('{"bad": true}'),
      throwsFormatException,
    );
    expect((await dbService.getShopProfile())!.shopName, 'Original Shop');

    // Valid restore restores deleted customer and transaction
    await dbService.restoreBackupJson(backupJson);
    final restoredCustomers = await dbService.getCustomersWithBalances();
    expect(restoredCustomers, hasLength(1));
    expect(restoredCustomers.first.netBalance, 650);
  });

  test('upsertCustomer preserves existing transactions when customer is edited', () async {
    final now = DateTime.utc(2026, 12, 29, 10, 0);
    final original = Customer(
      id: 'c_edit',
      name: 'Old Name',
      phone: '9876543210',
      creditLimit: 2000,
      createdAt: now,
      updatedAt: now,
    );
    await dbService.upsertCustomer(original);
    await dbService.addTransaction(
      LedgerTransaction(
        id: 't_keep_1',
        customerId: 'c_edit',
        type: TransactionType.gave,
        amount: 1200,
        createdAt: now,
        updatedAt: now,
      ),
    );
    await dbService.addTransaction(
      LedgerTransaction(
        id: 't_keep_2',
        customerId: 'c_edit',
        type: TransactionType.got,
        amount: 300,
        createdAt: now.add(const Duration(minutes: 1)),
        updatedAt: now.add(const Duration(minutes: 1)),
      ),
    );

    await dbService.upsertCustomer(
      original.copyWith(
        name: 'New Name',
        creditLimit: 5000,
        updatedAt: now.add(const Duration(minutes: 5)),
      ),
    );

    final updated = await dbService.getCustomerById('c_edit');
    final txs = await dbService.getTransactionsForCustomer('c_edit');
    expect(updated!.name, 'New Name');
    expect(updated.creditLimit, 5000);
    expect(txs, hasLength(2));
    expect(updated.netBalance, 900);
  });

  test('deleteTransaction removes persisted bill photo file inside photosDir', () async {
    final now = DateTime.utc(2026, 12, 29, 10, 0);
    await dbService.upsertCustomer(
      Customer(
        id: 'c_photo',
        name: 'Photo Cust',
        phone: '9876543210',
        createdAt: now,
        updatedAt: now,
      ),
    );
    final source = File('${tempDir.path}/picked.jpg');
    await source.writeAsBytes([1, 2, 3, 4]);
    final persistedPath = await dbService.persistBillPhoto(source.path);
    expect(await File(persistedPath).exists(), isTrue);

    await dbService.addTransaction(
      LedgerTransaction(
        id: 't_photo',
        customerId: 'c_photo',
        type: TransactionType.gave,
        amount: 500,
        billPhotoPath: persistedPath,
        createdAt: now,
        updatedAt: now,
      ),
    );

    await dbService.deleteTransaction('t_photo');
    expect(await File(persistedPath).exists(), isFalse);
  });

  test('upgrades v1 database to v2 preserving existing data and adding sync columns', () async {
    final v1Path = '${tempDir.path}/legacy_v1.db';
    final v1Db = await databaseFactoryFfi.openDatabase(
      v1Path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE shop_profile (
              id TEXT PRIMARY KEY,
              shop_name TEXT NOT NULL,
              owner_name TEXT NOT NULL,
              mobile TEXT NOT NULL,
              upi_id TEXT NOT NULL DEFAULT '',
              biometric_lock_enabled INTEGER NOT NULL DEFAULT 0,
              created_at TEXT NOT NULL,
              updated_at TEXT NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE customers (
              id TEXT PRIMARY KEY,
              name TEXT NOT NULL,
              phone TEXT NOT NULL,
              credit_limit INTEGER,
              created_at TEXT NOT NULL,
              updated_at TEXT NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE transactions (
              id TEXT PRIMARY KEY,
              customer_id TEXT NOT NULL,
              type TEXT NOT NULL,
              amount INTEGER NOT NULL,
              description TEXT NOT NULL DEFAULT '',
              payment_mode TEXT NOT NULL DEFAULT 'cash',
              due_date TEXT,
              bill_photo_path TEXT,
              created_at TEXT NOT NULL,
              updated_at TEXT NOT NULL
            )
          ''');
        },
      ),
    );
    final nowIso = DateTime.utc(2026, 12, 29, 9, 0).toIso8601String();
    await v1Db.insert('shop_profile', {
      'id': 'default',
      'shop_name': 'Legacy Shop',
      'owner_name': 'Owner',
      'mobile': '9876543210',
      'upi_id': '',
      'biometric_lock_enabled': 0,
      'created_at': nowIso,
      'updated_at': nowIso,
    });
    await v1Db.insert('customers', {
      'id': 'c_v1',
      'name': 'V1 Customer',
      'phone': '9811111111',
      'created_at': nowIso,
      'updated_at': nowIso,
    });
    await v1Db.insert('transactions', {
      'id': 't_v1',
      'customer_id': 'c_v1',
      'type': 'gave',
      'amount': 450,
      'description': 'Legacy item',
      'payment_mode': 'cash',
      'created_at': nowIso,
      'updated_at': nowIso,
    });
    await v1Db.close();

    final upgraded = DatabaseService(
      factory: databaseFactoryFfi,
      dbPath: v1Path,
      backupDirPath: '${tempDir.path}/backups_v1',
      photosDirPath: '${tempDir.path}/photos_v1',
    );
    addTearDown(upgraded.close);

    final customers = await upgraded.getCustomersWithBalances();
    expect(customers, hasLength(1));
    expect(customers.first.netBalance, 450);

    final pending = await upgraded.getPendingSyncData();
    expect(pending.shopProfile?.shopName, 'Legacy Shop');
    expect(pending.customers, hasLength(1));
    expect(pending.transactions, hasLength(1));

    expect(await upgraded.getLastPulledAt(), isNull);
    final pullTime = DateTime.utc(2026, 12, 29, 12, 0);
    await upgraded.setLastPulledAt(pullTime);
    expect(await upgraded.getLastPulledAt(), pullTime);
  });

  test('soft-deletes customers and transactions when userScopeId is set', () async {
    final userDb = DatabaseService(
      factory: databaseFactoryFfi,
      dbPath: '${tempDir.path}/user_a.db',
      backupDirPath: '${tempDir.path}/backups_user_a',
      photosDirPath: '${tempDir.path}/photos_user_a',
      userScopeId: 'user-a-uuid',
    );
    addTearDown(userDb.close);

    final now = DateTime.utc(2026, 12, 29, 10, 0);
    await userDb.upsertCustomer(
      Customer(
        id: 'c_del',
        name: 'To Delete',
        phone: '9800000000',
        createdAt: now,
        updatedAt: now,
      ),
    );
    final source = File('${tempDir.path}/bill_del.jpg');
    await source.writeAsBytes([10, 20, 30]);
    final persisted = await userDb.persistBillPhoto(source.path);
    await userDb.addTransaction(
      LedgerTransaction(
        id: 't_del',
        customerId: 'c_del',
        type: TransactionType.gave,
        amount: 300,
        billPhotoPath: persisted,
        createdAt: now,
        updatedAt: now,
      ),
    );

    await userDb.deleteTransaction('t_del');
    expect(await File(persisted).exists(), isFalse);
    expect(await userDb.getTransactionsForCustomer('c_del'), isEmpty);

    await userDb.deleteCustomer('c_del');
    expect(await userDb.getCustomerById('c_del'), isNull);
    expect(await userDb.getCustomersWithBalances(), isEmpty);

    final exported = jsonDecode(await userDb.exportBackupJson()) as Map<String, dynamic>;
    expect(exported['customers'], isEmpty);
    expect(exported['transactions'], isEmpty);

    final pending = await userDb.getPendingSyncData();
    expect(pending.customers, hasLength(1));
    expect(pending.customers.first.deletedAt, isNotNull);
    expect(pending.transactions, hasLength(1));
    expect(pending.transactions.first.deletedAt, isNotNull);
  });

  test('isolates databases per userScopeId and imports guest data cleanly', () async {
    databaseFactoryFfi.setDatabasesPath('${tempDir.path}/scoped_dbs');
    final guestDb = DatabaseService(factory: databaseFactoryFfi);
    final userADb = DatabaseService(
      factory: databaseFactoryFfi,
      userScopeId: 'user-a@example.com',
    );
    final userBDb = DatabaseService(
      factory: databaseFactoryFfi,
      userScopeId: 'user-b@example.com',
    );
    addTearDown(() async {
      await guestDb.close();
      await userADb.close();
      await userBDb.close();
    });

    final now = DateTime.utc(2026, 12, 29, 10, 0);
    await guestDb.saveShopProfile(
      ShopProfile(
        shopName: 'Guest Kirana',
        ownerName: 'Guest Owner',
        mobile: '9876543210',
        upiId: 'guest@upi',
        createdAt: now,
        updatedAt: now,
      ),
    );
    await guestDb.upsertCustomer(
      Customer(
        id: 'cg_1',
        name: 'Guest Customer',
        phone: '9811111111',
        createdAt: now,
        updatedAt: now,
      ),
    );
    await guestDb.addTransaction(
      LedgerTransaction(
        id: 'tg_1',
        customerId: 'cg_1',
        type: TransactionType.gave,
        amount: 250,
        createdAt: now,
        updatedAt: now,
      ),
    );

    expect(await userADb.hasAnyUserData(), isFalse);
    expect(await userBDb.hasAnyUserData(), isFalse);

    await userADb.importFromGuestDatabase(guestDb);
    expect(await userADb.hasAnyUserData(), isTrue);
    expect((await userADb.getShopProfile())?.shopName, 'Guest Kirana');
    expect((await userADb.getCustomersWithBalances()).first.netBalance, 250);

    // User B remains completely isolated.
    expect(await userBDb.hasAnyUserData(), isFalse);
    expect(await userBDb.getCustomersWithBalances(), isEmpty);
  });
}
