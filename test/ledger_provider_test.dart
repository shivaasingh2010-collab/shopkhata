import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shopkhata/models/ledger_transaction.dart';
import 'package:shopkhata/models/shop_profile.dart';
import 'package:shopkhata/providers/ledger_provider.dart';
import 'package:shopkhata/services/database_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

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
}
