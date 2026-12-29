import 'dart:convert';
import 'dart:io';

import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/customer.dart';
import '../models/ledger_transaction.dart';
import '../models/shop_profile.dart';

class LedgerTransactionWithRunningBalance {
  final LedgerTransaction transaction;
  final int runningBalance;

  const LedgerTransactionWithRunningBalance({
    required this.transaction,
    required this.runningBalance,
  });
}

class CreditLimitCheckResult {
  final CreditLimitLevel level;
  final int projectedBalance;
  final int? creditLimit;
  final int excessAmount;

  const CreditLimitCheckResult({
    required this.level,
    required this.projectedBalance,
    required this.creditLimit,
    required this.excessAmount,
  });
}

class DashboardSummary {
  final int totalReceivable;
  final int totalPayable;
  final int overdueCount;
  final int dueTodayCount;

  const DashboardSummary({
    required this.totalReceivable,
    required this.totalPayable,
    required this.overdueCount,
    required this.dueTodayCount,
  });

  static const empty = DashboardSummary(
    totalReceivable: 0,
    totalPayable: 0,
    overdueCount: 0,
    dueTodayCount: 0,
  );
}

class PendingSyncData {
  final ShopProfile? shopProfile;
  final List<Customer> customers;
  final List<LedgerTransaction> transactions;

  const PendingSyncData({
    required this.shopProfile,
    required this.customers,
    required this.transactions,
  });

  bool get isEmpty =>
      shopProfile == null && customers.isEmpty && transactions.isEmpty;
}

class DatabaseService {
  static const int _schemaVersion = 2;
  static const String _lastPulledAtKey = 'last_pulled_at';

  final DatabaseFactory? factory;
  final String? dbPath;
  final String? backupDirPath;
  final String? photosDirPath;
  final String? userScopeId;

  Database? _database;

  DatabaseService({
    this.factory,
    this.dbPath,
    this.backupDirPath,
    this.photosDirPath,
    this.userScopeId,
  });

  static String sanitizeUserScopeId(String rawId) {
    return rawId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
  }

  Future<String> _resolveDbPath() async {
    if (dbPath != null) return dbPath!;
    final dbFactory = factory ?? databaseFactory;
    final dbDir = await dbFactory.getDatabasesPath();
    if (userScopeId != null) {
      final safeId = sanitizeUserScopeId(userScopeId!);
      return p.join(dbDir, 'shopkhata_user_$safeId.db');
    }
    final legacyPath = p.join(dbDir, 'shopkhata_ledger.db');
    if (await File(legacyPath).exists()) {
      return legacyPath;
    }
    return p.join(dbDir, 'shopkhata_guest.db');
  }

  Future<Database> get database async {
    if (_database != null && _database!.isOpen) {
      return _database!;
    }
    final dbFactory = factory ?? databaseFactory;
    final path = await _resolveDbPath();
    if (path != inMemoryDatabasePath) {
      final parentDir = Directory(p.dirname(path));
      if (!parentDir.existsSync()) {
        parentDir.createSync(recursive: true);
      }
    }
    _database = await dbFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: _schemaVersion,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: _onCreate,
        onUpgrade: _onUpgrade,
      ),
    );
    return _database!;
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE shop_profile (
        id TEXT PRIMARY KEY,
        shop_name TEXT NOT NULL,
        owner_name TEXT NOT NULL,
        mobile TEXT NOT NULL,
        upi_id TEXT NOT NULL DEFAULT '',
        biometric_lock_enabled INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        sync_status TEXT NOT NULL DEFAULT 'pending'
      )
    ''');

    await db.execute('''
      CREATE TABLE customers (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        phone TEXT NOT NULL,
        credit_limit INTEGER,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        sync_status TEXT NOT NULL DEFAULT 'pending',
        deleted_at TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE transactions (
        id TEXT PRIMARY KEY,
        customer_id TEXT NOT NULL,
        type TEXT NOT NULL CHECK (type IN ('gave', 'got')),
        amount INTEGER NOT NULL CHECK (amount > 0),
        description TEXT NOT NULL DEFAULT '',
        payment_mode TEXT NOT NULL DEFAULT 'cash',
        due_date TEXT,
        bill_photo_path TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        sync_status TEXT NOT NULL DEFAULT 'pending',
        deleted_at TEXT,
        FOREIGN KEY (customer_id) REFERENCES customers (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE sync_metadata (
        key TEXT PRIMARY KEY,
        value TEXT
      )
    ''');

    await db.execute('''
      CREATE INDEX idx_transactions_customer_created
      ON transactions (customer_id, created_at ASC, id ASC)
    ''');
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await db.execute(
        "ALTER TABLE shop_profile ADD COLUMN sync_status TEXT NOT NULL DEFAULT 'pending'",
      );
      await db.execute(
        "ALTER TABLE customers ADD COLUMN sync_status TEXT NOT NULL DEFAULT 'pending'",
      );
      await db.execute('ALTER TABLE customers ADD COLUMN deleted_at TEXT');
      await db.execute(
        "ALTER TABLE transactions ADD COLUMN sync_status TEXT NOT NULL DEFAULT 'pending'",
      );
      await db.execute('ALTER TABLE transactions ADD COLUMN deleted_at TEXT');
      await db.execute('''
        CREATE TABLE IF NOT EXISTS sync_metadata (
          key TEXT PRIMARY KEY,
          value TEXT
        )
      ''');
    }
  }

  Future<void> close() async {
    final db = _database;
    _database = null;
    if (db != null && db.isOpen) {
      await db.close();
    }
  }

  Future<ShopProfile?> getShopProfile() async {
    final db = await database;
    final rows = await db.query('shop_profile', limit: 1);
    if (rows.isEmpty) return null;
    return ShopProfile.fromMap(rows.first);
  }

  Future<void> saveShopProfile(ShopProfile profile) async {
    final db = await database;
    final map = profile.copyWith(syncStatus: 'pending').toMap();
    await db.insert(
      'shop_profile',
      map,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> upsertCustomer(Customer customer) async {
    final db = await database;
    await db.transaction((txn) async {
      final updated = await txn.update(
        'customers',
        {
          'name': customer.name,
          'phone': customer.phone,
          'credit_limit': customer.creditLimit,
          'updated_at': customer.updatedAt.toUtc().toIso8601String(),
          'sync_status': 'pending',
          'deleted_at': customer.deletedAt?.toUtc().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [customer.id],
      );
      if (updated == 0) {
        await txn.insert(
          'customers',
          customer.copyWith(syncStatus: 'pending').toMap(),
        );
      }
    });
  }

  Future<void> deleteCustomer(String customerId) async {
    final db = await database;
    final rows = await db.query(
      'transactions',
      columns: ['bill_photo_path'],
      where: 'customer_id = ? AND bill_photo_path IS NOT NULL',
      whereArgs: [customerId],
    );
    if (userScopeId != null) {
      final nowIso = DateTime.now().toUtc().toIso8601String();
      await db.transaction((txn) async {
        await txn.update(
          'transactions',
          {
            'deleted_at': nowIso,
            'updated_at': nowIso,
            'sync_status': 'pending',
            'bill_photo_path': null,
          },
          where: 'customer_id = ? AND deleted_at IS NULL',
          whereArgs: [customerId],
        );
        await txn.update(
          'customers',
          {
            'deleted_at': nowIso,
            'updated_at': nowIso,
            'sync_status': 'pending',
          },
          where: 'id = ?',
          whereArgs: [customerId],
        );
      });
    } else {
      await db.delete('customers', where: 'id = ?', whereArgs: [customerId]);
    }
    for (final row in rows) {
      await _deleteManagedPhotoIfExists(row['bill_photo_path'] as String?);
    }
  }

  Future<void> addTransaction(LedgerTransaction tx) async {
    final db = await database;
    await db.insert(
      'transactions',
      tx.copyWith(syncStatus: 'pending').toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteTransaction(String txId) async {
    final db = await database;
    final rows = await db.query(
      'transactions',
      columns: ['bill_photo_path'],
      where: 'id = ?',
      whereArgs: [txId],
      limit: 1,
    );
    if (userScopeId != null) {
      final nowIso = DateTime.now().toUtc().toIso8601String();
      await db.update(
        'transactions',
        {
          'deleted_at': nowIso,
          'updated_at': nowIso,
          'sync_status': 'pending',
          'bill_photo_path': null,
        },
        where: 'id = ?',
        whereArgs: [txId],
      );
    } else {
      await db.delete('transactions', where: 'id = ?', whereArgs: [txId]);
    }
    if (rows.isNotEmpty) {
      await _deleteManagedPhotoIfExists(
        rows.first['bill_photo_path'] as String?,
      );
    }
  }

  Future<String> _getPhotosDirectoryPath() async {
    if (photosDirPath != null) return photosDirPath!;
    final dbFactory = factory ?? databaseFactory;
    final baseDir = p.dirname(await dbFactory.getDatabasesPath());
    if (userScopeId != null) {
      return p.join(baseDir, 'bill_photos_${sanitizeUserScopeId(userScopeId!)}');
    }
    return p.join(baseDir, 'bill_photos');
  }

  Future<void> _deleteManagedPhotoIfExists(String? photoPath) async {
    if (photoPath == null || photoPath.trim().isEmpty) return;
    final managedDir = p.normalize(await _getPhotosDirectoryPath());
    final normalizedPhoto = p.normalize(photoPath);
    if (!p.isWithin(managedDir, normalizedPhoto)) return;
    final file = File(normalizedPhoto);
    if (await file.exists()) {
      await file.delete();
    }
  }

  Future<List<LedgerTransaction>> getTransactionsForCustomer(
    String customerId,
  ) async {
    final db = await database;
    final rows = await db.query(
      'transactions',
      where: 'customer_id = ? AND deleted_at IS NULL',
      whereArgs: [customerId],
      orderBy: 'created_at ASC, id ASC',
    );
    return rows.map(LedgerTransaction.fromMap).toList();
  }

  Future<List<LedgerTransactionWithRunningBalance>> getChronologicalLedger(
    String customerId,
  ) async {
    final txs = await getTransactionsForCustomer(customerId);
    var running = 0;
    final result = <LedgerTransactionWithRunningBalance>[];
    for (final tx in txs) {
      running += tx.type == TransactionType.gave ? tx.amount : -tx.amount;
      result.add(
        LedgerTransactionWithRunningBalance(
          transaction: tx,
          runningBalance: running,
        ),
      );
    }
    return result;
  }

  Future<Customer?> getCustomerById(
    String customerId, {
    DateTime? asOfDate,
  }) async {
    final db = await database;
    final rows = await db.query(
      'customers',
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [customerId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final baseCustomer = Customer.fromMap(rows.first);
    final txs = await getTransactionsForCustomer(customerId);
    return _hydrateCustomer(baseCustomer, txs, asOfDate: asOfDate);
  }

  Future<List<Customer>> getCustomersWithBalances({DateTime? asOfDate}) async {
    final db = await database;
    final customerRows = await db.query(
      'customers',
      where: 'deleted_at IS NULL',
    );
    if (customerRows.isEmpty) return const [];

    final txRows = await db.query(
      'transactions',
      where: 'deleted_at IS NULL',
      orderBy: 'created_at ASC, id ASC',
    );
    final groupedTxs = <String, List<LedgerTransaction>>{};
    for (final row in txRows) {
      final tx = LedgerTransaction.fromMap(row);
      groupedTxs.putIfAbsent(tx.customerId, () => []).add(tx);
    }

    final customers = customerRows
        .map(Customer.fromMap)
        .map(
          (c) => _hydrateCustomer(
            c,
            groupedTxs[c.id] ?? const [],
            asOfDate: asOfDate,
          ),
        )
        .toList();

    customers.sort((a, b) {
      final priorityDiff = _statusPriority(a.dueStatus).compareTo(
        _statusPriority(b.dueStatus),
      );
      if (priorityDiff != 0) return priorityDiff;
      final aTime = a.lastTransactionAt ?? a.updatedAt;
      final bTime = b.lastTransactionAt ?? b.updatedAt;
      return bTime.compareTo(aTime);
    });
    return customers;
  }

  int _statusPriority(DueStatus status) {
    return switch (status) {
      DueStatus.overdue => 0,
      DueStatus.dueToday => 1,
      DueStatus.open => 2,
      DueStatus.payable => 3,
      DueStatus.settled => 4,
    };
  }

  Customer _hydrateCustomer(
    Customer base,
    List<LedgerTransaction> chronologicalTxs, {
    DateTime? asOfDate,
  }) {
    final reference = asOfDate ?? DateTime.now();
    final today = DateTime(reference.year, reference.month, reference.day);

    var totalGave = 0;
    var totalGot = 0;
    DateTime? lastTxAt;

    for (final tx in chronologicalTxs) {
      if (tx.type == TransactionType.gave) {
        totalGave += tx.amount;
      } else {
        totalGot += tx.amount;
      }
      if (lastTxAt == null || tx.createdAt.isAfter(lastTxAt)) {
        lastTxAt = tx.createdAt;
      }
    }

    final netBalance = totalGave - totalGot;
    if (netBalance < 0) {
      return base.copyWith(
        netBalance: netBalance,
        totalGave: totalGave,
        totalGot: totalGot,
        clearNextDueDate: true,
        dueStatus: DueStatus.payable,
        lastTransactionAt: lastTxAt,
      );
    }
    if (netBalance == 0) {
      return base.copyWith(
        netBalance: 0,
        totalGave: totalGave,
        totalGot: totalGot,
        clearNextDueDate: true,
        dueStatus: DueStatus.settled,
        lastTransactionAt: lastTxAt,
      );
    }

    // FIFO settlement: apply cumulative YOU GOT payments against chronological YOU GAVE rows.
    var remainingGot = totalGot;
    DateTime? earliestUnpaidDue;

    for (final tx in chronologicalTxs) {
      if (tx.type != TransactionType.gave) continue;
      if (remainingGot >= tx.amount) {
        remainingGot -= tx.amount;
        continue;
      }
      remainingGot = 0;
      if (tx.dueDate != null) {
        final d = DateTime(tx.dueDate!.year, tx.dueDate!.month, tx.dueDate!.day);
        if (earliestUnpaidDue == null || d.isBefore(earliestUnpaidDue)) {
          earliestUnpaidDue = d;
        }
      }
    }

    final DueStatus status;
    if (earliestUnpaidDue == null) {
      status = DueStatus.open;
    } else if (earliestUnpaidDue.isBefore(today)) {
      status = DueStatus.overdue;
    } else if (earliestUnpaidDue == today) {
      status = DueStatus.dueToday;
    } else {
      status = DueStatus.open;
    }

    return base.copyWith(
      netBalance: netBalance,
      totalGave: totalGave,
      totalGot: totalGot,
      nextDueDate: earliestUnpaidDue,
      clearNextDueDate: earliestUnpaidDue == null,
      dueStatus: status,
      lastTransactionAt: lastTxAt,
    );
  }

  CreditLimitCheckResult checkCreditLimit(
    Customer customer,
    int additionalGaveAmount,
  ) {
    final limit = customer.creditLimit;
    final projected = customer.netBalance + additionalGaveAmount;
    if (limit == null || limit <= 0) {
      return CreditLimitCheckResult(
        level: CreditLimitLevel.none,
        projectedBalance: projected,
        creditLimit: null,
        excessAmount: 0,
      );
    }
    if (projected > limit) {
      return CreditLimitCheckResult(
        level: CreditLimitLevel.exceeded,
        projectedBalance: projected,
        creditLimit: limit,
        excessAmount: projected - limit,
      );
    }
    if (projected >= (limit * 0.75).ceil()) {
      return CreditLimitCheckResult(
        level: CreditLimitLevel.approaching,
        projectedBalance: projected,
        creditLimit: limit,
        excessAmount: 0,
      );
    }
    return CreditLimitCheckResult(
      level: CreditLimitLevel.withinLimit,
      projectedBalance: projected,
      creditLimit: limit,
      excessAmount: 0,
    );
  }

  Future<DashboardSummary> getDashboardSummary({DateTime? asOfDate}) async {
    final customers = await getCustomersWithBalances(asOfDate: asOfDate);
    var totalReceivable = 0;
    var totalPayable = 0;
    var overdueCount = 0;
    var dueTodayCount = 0;

    for (final c in customers) {
      if (c.netBalance > 0) {
        totalReceivable += c.netBalance;
      } else if (c.netBalance < 0) {
        totalPayable += c.netBalance.abs();
      }
      if (c.dueStatus == DueStatus.overdue) {
        overdueCount++;
      } else if (c.dueStatus == DueStatus.dueToday) {
        dueTodayCount++;
      }
    }

    return DashboardSummary(
      totalReceivable: totalReceivable,
      totalPayable: totalPayable,
      overdueCount: overdueCount,
      dueTodayCount: dueTodayCount,
    );
  }

  Future<String> persistBillPhoto(String sourcePath) async {
    final source = File(sourcePath);
    if (!await source.exists()) {
      return sourcePath;
    }
    final dir = Directory(await _getPhotosDirectoryPath());
    await dir.create(recursive: true);

    final ext = p.extension(sourcePath).isEmpty ? '.jpg' : p.extension(sourcePath);
    final fileName = 'bill_${DateTime.now().microsecondsSinceEpoch}$ext';
    final destPath = p.join(dir.path, fileName);
    await source.copy(destPath);
    return destPath;
  }

  Future<String> exportBackupJson() async {
    final db = await database;
    final profileRows = await db.query('shop_profile', limit: 1);
    final customerRows = await db.query(
      'customers',
      where: 'deleted_at IS NULL',
      orderBy: 'created_at ASC',
    );
    final txRows = await db.query(
      'transactions',
      where: 'deleted_at IS NULL',
      orderBy: 'created_at ASC, id ASC',
    );

    final payload = {
      'schemaVersion': _schemaVersion,
      'app': 'ShopKhata',
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'shopProfile': profileRows.isEmpty ? null : profileRows.first,
      'customers': customerRows,
      'transactions': txRows,
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  Future<Directory> _getBackupDirectory() async {
    final String dirPath;
    if (backupDirPath != null) {
      dirPath = backupDirPath!;
    } else {
      final dbFactory = factory ?? databaseFactory;
      final baseDir = p.dirname(await dbFactory.getDatabasesPath());
      if (userScopeId != null) {
        dirPath = p.join(baseDir, 'backups_${sanitizeUserScopeId(userScopeId!)}');
      } else {
        dirPath = p.join(baseDir, 'backups');
      }
    }
    final dir = Directory(dirPath);
    await dir.create(recursive: true);
    return dir;
  }

  Future<File> saveLocalBackupFile() async {
    final dir = await _getBackupDirectory();
    final stamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
    final file = File(p.join(dir.path, 'shopkhata_backup_$stamp.json'));
    final json = await exportBackupJson();
    await file.writeAsString(json);
    return file;
  }

  Future<List<File>> listLocalBackupFiles() async {
    final dir = await _getBackupDirectory();
    if (!await dir.exists()) return const [];
    final files = dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.toLowerCase().endsWith('.json'))
        .toList();
    files.sort(
      (a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()),
    );
    return files;
  }

  Future<void> restoreBackupJson(String jsonString) async {
    final dynamic decoded;
    try {
      decoded = jsonDecode(jsonString);
    } catch (e) {
      throw FormatException('Invalid JSON backup: $e');
    }

    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Backup root must be a JSON object.');
    }
    final version = decoded['schemaVersion'];
    if (version is! int || (version != 1 && version != _schemaVersion)) {
      throw FormatException('Unsupported backup schemaVersion: $version');
    }
    final rawCustomers = decoded['customers'];
    final rawTransactions = decoded['transactions'];
    if (rawCustomers is! List || rawTransactions is! List) {
      throw const FormatException(
        'Backup must contain customers and transactions arrays.',
      );
    }

    ShopProfile? parsedProfile;
    final rawProfile = decoded['shopProfile'];
    if (rawProfile != null) {
      if (rawProfile is! Map) {
        throw const FormatException('Invalid shopProfile entry in backup.');
      }
      try {
        parsedProfile = ShopProfile.fromMap(
          Map<String, dynamic>.from(rawProfile),
        ).copyWith(syncStatus: 'pending');
      } catch (e) {
        throw FormatException('Malformed shopProfile in backup: $e');
      }
    }

    final parsedCustomers = <Customer>[];
    final customerIds = <String>{};
    for (final item in rawCustomers) {
      if (item is! Map) {
        throw const FormatException('Invalid customer item in backup.');
      }
      try {
        final customer = Customer.fromMap(
          Map<String, dynamic>.from(item),
        ).copyWith(syncStatus: 'pending');
        parsedCustomers.add(customer);
        customerIds.add(customer.id);
      } catch (e) {
        throw FormatException('Malformed customer in backup: $e');
      }
    }

    final parsedTransactions = <LedgerTransaction>[];
    for (final item in rawTransactions) {
      if (item is! Map) {
        throw const FormatException('Invalid transaction item in backup.');
      }
      try {
        final tx = LedgerTransaction.fromMap(
          Map<String, dynamic>.from(item),
        ).copyWith(syncStatus: 'pending');
        if (tx.amount <= 0) {
          throw const FormatException('Transaction amount must be positive.');
        }
        if (!customerIds.contains(tx.customerId)) {
          throw FormatException(
            'Transaction ${tx.id} references unknown customer ${tx.customerId}.',
          );
        }
        parsedTransactions.add(tx);
      } catch (e) {
        if (e is FormatException) rethrow;
        throw FormatException('Malformed transaction in backup: $e');
      }
    }

    final db = await database;
    final profileToRestore = parsedProfile;
    await db.transaction((txn) async {
      await txn.delete('transactions');
      await txn.delete('customers');
      if (profileToRestore != null) {
        await txn.delete('shop_profile');
        await txn.insert('shop_profile', profileToRestore.toMap());
      }
      for (final customer in parsedCustomers) {
        await txn.insert('customers', customer.toMap());
      }
      for (final tx in parsedTransactions) {
        await txn.insert('transactions', tx.toMap());
      }
    });
  }

  Future<PendingSyncData> getPendingSyncData() async {
    final db = await database;
    final profileRows = await db.query(
      'shop_profile',
      where: "sync_status = 'pending'",
      limit: 1,
    );
    final customerRows = await db.query(
      'customers',
      where: "sync_status = 'pending'",
      orderBy: 'updated_at ASC',
    );
    final txRows = await db.query(
      'transactions',
      where: "sync_status = 'pending'",
      orderBy: 'updated_at ASC',
    );
    return PendingSyncData(
      shopProfile: profileRows.isEmpty
          ? null
          : ShopProfile.fromMap(profileRows.first),
      customers: customerRows.map(Customer.fromMap).toList(),
      transactions: txRows.map(LedgerTransaction.fromMap).toList(),
    );
  }

  Future<void> markSynced({
    String? shopProfileId,
    List<String> customerIds = const [],
    List<String> transactionIds = const [],
  }) async {
    final db = await database;
    await db.transaction((txn) async {
      if (shopProfileId != null) {
        await txn.update(
          'shop_profile',
          {'sync_status': 'synced'},
          where: 'id = ?',
          whereArgs: [shopProfileId],
        );
      }
      for (final id in customerIds) {
        await txn.update(
          'customers',
          {'sync_status': 'synced'},
          where: 'id = ?',
          whereArgs: [id],
        );
      }
      for (final id in transactionIds) {
        await txn.update(
          'transactions',
          {'sync_status': 'synced'},
          where: 'id = ?',
          whereArgs: [id],
        );
      }
    });
  }

  Future<void> applyRemoteDelta({
    ShopProfile? shopProfile,
    List<Customer> customers = const [],
    List<LedgerTransaction> transactions = const [],
  }) async {
    final db = await database;
    await db.transaction((txn) async {
      if (shopProfile != null) {
        final existing = await txn.query(
          'shop_profile',
          columns: ['updated_at', 'sync_status'],
          where: 'id = ?',
          whereArgs: [shopProfile.id],
          limit: 1,
        );
        final shouldApply = _shouldApplyRemote(
          existing,
          shopProfile.updatedAt,
        );
        if (shouldApply) {
          await txn.insert(
            'shop_profile',
            shopProfile.copyWith(syncStatus: 'synced').toMap(),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      }

      for (final customer in customers) {
        final existing = await txn.query(
          'customers',
          columns: ['updated_at', 'sync_status'],
          where: 'id = ?',
          whereArgs: [customer.id],
          limit: 1,
        );
        if (_shouldApplyRemote(existing, customer.updatedAt)) {
          await txn.insert(
            'customers',
            customer.copyWith(syncStatus: 'synced').toMap(),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      }

      for (final tx in transactions) {
        final existing = await txn.query(
          'transactions',
          columns: ['updated_at', 'sync_status'],
          where: 'id = ?',
          whereArgs: [tx.id],
          limit: 1,
        );
        if (_shouldApplyRemote(existing, tx.updatedAt)) {
          await txn.insert(
            'transactions',
            tx.copyWith(syncStatus: 'synced').toMap(),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      }
    });
  }

  bool _shouldApplyRemote(
    List<Map<String, Object?>> existingRows,
    DateTime remoteUpdatedAt,
  ) {
    if (existingRows.isEmpty) return true;
    final row = existingRows.first;
    final localStatus = row['sync_status'] as String?;
    if (localStatus != 'pending') return true;
    final localUpdatedRaw = row['updated_at'] as String?;
    if (localUpdatedRaw == null) return true;
    final localUpdatedAt = DateTime.parse(localUpdatedRaw).toUtc();
    return !remoteUpdatedAt.toUtc().isBefore(localUpdatedAt);
  }

  Future<DateTime?> getLastPulledAt() async {
    final db = await database;
    final rows = await db.query(
      'sync_metadata',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [_lastPulledAtKey],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final raw = rows.first['value'] as String?;
    if (raw == null || raw.isEmpty) return null;
    return DateTime.tryParse(raw)?.toUtc();
  }

  Future<void> setLastPulledAt(DateTime timestamp) async {
    final db = await database;
    await db.insert(
      'sync_metadata',
      {
        'key': _lastPulledAtKey,
        'value': timestamp.toUtc().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<bool> hasAnyUserData() async {
    final db = await database;
    final profiles = await db.query('shop_profile', columns: ['id'], limit: 1);
    if (profiles.isNotEmpty) return true;
    final customers = await db.query(
      'customers',
      columns: ['id'],
      where: 'deleted_at IS NULL',
      limit: 1,
    );
    if (customers.isNotEmpty) return true;
    final txs = await db.query(
      'transactions',
      columns: ['id'],
      where: 'deleted_at IS NULL',
      limit: 1,
    );
    return txs.isNotEmpty;
  }

  Future<void> importFromGuestDatabase(DatabaseService guestDb) async {
    final guestProfile = await guestDb.getShopProfile();
    final guestDatabase = await guestDb.database;
    final guestCustomerRows = await guestDatabase.query(
      'customers',
      where: 'deleted_at IS NULL',
      orderBy: 'created_at ASC',
    );
    final guestTxRows = await guestDatabase.query(
      'transactions',
      where: 'deleted_at IS NULL',
      orderBy: 'created_at ASC, id ASC',
    );

    final customers = guestCustomerRows
        .map((r) => Customer.fromMap(r).copyWith(syncStatus: 'pending'))
        .toList();

    final transactions = <LedgerTransaction>[];
    for (final row in guestTxRows) {
      var tx = LedgerTransaction.fromMap(row).copyWith(syncStatus: 'pending');
      final photoPath = tx.billPhotoPath;
      if (photoPath != null && photoPath.isNotEmpty) {
        final photoFile = File(photoPath);
        if (await photoFile.exists()) {
          final copiedPath = await persistBillPhoto(photoPath);
          tx = tx.copyWith(billPhotoPath: copiedPath);
        }
      }
      transactions.add(tx);
    }

    final db = await database;
    await db.transaction((txn) async {
      if (guestProfile != null) {
        final existingProfiles = await txn.query(
          'shop_profile',
          columns: ['id'],
          limit: 1,
        );
        if (existingProfiles.isEmpty) {
          await txn.insert(
            'shop_profile',
            guestProfile.copyWith(syncStatus: 'pending').toMap(),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      }
      for (final customer in customers) {
        await txn.insert(
          'customers',
          customer.toMap(),
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
      for (final tx in transactions) {
        await txn.insert(
          'transactions',
          tx.toMap(),
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    });
  }
}
