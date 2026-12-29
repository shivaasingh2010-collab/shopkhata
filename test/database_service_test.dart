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
    expect(jsonDecode(backupJson)['schemaVersion'], 1);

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
}
