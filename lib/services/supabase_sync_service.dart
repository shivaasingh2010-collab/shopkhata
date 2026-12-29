import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/customer.dart';
import '../models/ledger_transaction.dart';
import '../models/shop_profile.dart';
import 'database_service.dart';

class RemoteDelta {
  final ShopProfile? shopProfile;
  final List<Customer> customers;
  final List<LedgerTransaction> transactions;
  final DateTime serverTimestamp;

  const RemoteDelta({
    this.shopProfile,
    this.customers = const [],
    this.transactions = const [],
    required this.serverTimestamp,
  });
}

enum SyncOutcome { synced, offline, skipped, failed }

class SyncResult {
  final SyncOutcome outcome;
  final int pushedCount;
  final int pulledCount;
  final String? errorMessage;

  const SyncResult({
    required this.outcome,
    this.pushedCount = 0,
    this.pulledCount = 0,
    this.errorMessage,
  });

  bool get isSuccess => outcome == SyncOutcome.synced;
}

abstract class SyncRemoteGateway {
  Future<String?> uploadBillPhoto({
    required String userId,
    required String transactionId,
    required String localFilePath,
  });

  Future<void> upsertShopProfile({
    required String userId,
    required ShopProfile profile,
  });

  Future<void> upsertCustomers({
    required String userId,
    required List<Customer> customers,
  });

  Future<void> upsertTransactions({
    required String userId,
    required List<LedgerTransaction> transactions,
  });

  Future<RemoteDelta> fetchDelta({
    required String userId,
    DateTime? since,
  });
}

class SupabaseSyncGateway implements SyncRemoteGateway {
  static const String billPhotosBucket = 'bill-photos';

  final SupabaseClient client;

  const SupabaseSyncGateway(this.client);

  @override
  Future<String?> uploadBillPhoto({
    required String userId,
    required String transactionId,
    required String localFilePath,
  }) async {
    final file = File(localFilePath);
    if (!await file.exists()) return null;
    final storagePath = '$userId/$transactionId.jpg';
    final bytes = await file.readAsBytes();
    await client.storage.from(billPhotosBucket).uploadBinary(
          storagePath,
          bytes,
          fileOptions: const FileOptions(
            upsert: true,
            contentType: 'image/jpeg',
          ),
        );
    return storagePath;
  }

  @override
  Future<void> upsertShopProfile({
    required String userId,
    required ShopProfile profile,
  }) async {
    await client.from('shop_profiles').upsert(
      {
        'id': profile.id,
        'user_id': userId,
        'shop_name': profile.shopName,
        'owner_name': profile.ownerName,
        'mobile': profile.mobile,
        'upi_id': profile.upiId,
        'biometric_lock_enabled': profile.biometricLockEnabled,
        'created_at': profile.createdAt.toUtc().toIso8601String(),
        'updated_at': profile.updatedAt.toUtc().toIso8601String(),
      },
      onConflict: 'user_id,id',
    );
  }

  @override
  Future<void> upsertCustomers({
    required String userId,
    required List<Customer> customers,
  }) async {
    if (customers.isEmpty) return;
    final rows = customers
        .map(
          (c) => {
            'id': c.id,
            'user_id': userId,
            'name': c.name,
            'phone': c.phone,
            'credit_limit': c.creditLimit,
            'created_at': c.createdAt.toUtc().toIso8601String(),
            'updated_at': c.updatedAt.toUtc().toIso8601String(),
            'deleted_at': c.deletedAt?.toUtc().toIso8601String(),
          },
        )
        .toList();
    await client.from('customers').upsert(rows, onConflict: 'user_id,id');
  }

  @override
  Future<void> upsertTransactions({
    required String userId,
    required List<LedgerTransaction> transactions,
  }) async {
    if (transactions.isEmpty) return;
    final rows = transactions
        .map(
          (tx) => {
            'id': tx.id,
            'user_id': userId,
            'customer_id': tx.customerId,
            'type': tx.type.dbValue,
            'amount': tx.amount,
            'description': tx.description,
            'payment_mode': tx.paymentMode.dbValue,
            'due_date': tx.toMap()['due_date'],
            'bill_photo_path': tx.billPhotoPath,
            'created_at': tx.createdAt.toUtc().toIso8601String(),
            'updated_at': tx.updatedAt.toUtc().toIso8601String(),
            'deleted_at': tx.deletedAt?.toUtc().toIso8601String(),
          },
        )
        .toList();
    await client.from('transactions').upsert(rows, onConflict: 'user_id,id');
  }

  @override
  Future<RemoteDelta> fetchDelta({
    required String userId,
    DateTime? since,
  }) async {
    final sinceIso = since?.toUtc().toIso8601String();

    var profileQuery =
        client.from('shop_profiles').select().eq('user_id', userId);
    if (sinceIso != null) {
      profileQuery = profileQuery.gt('updated_at', sinceIso);
    }
    final profileRows = await profileQuery.order('updated_at', ascending: true);

    var customerQuery =
        client.from('customers').select().eq('user_id', userId);
    if (sinceIso != null) {
      customerQuery = customerQuery.gt('updated_at', sinceIso);
    }
    final customerRows =
        await customerQuery.order('updated_at', ascending: true);

    var txQuery = client.from('transactions').select().eq('user_id', userId);
    if (sinceIso != null) {
      txQuery = txQuery.gt('updated_at', sinceIso);
    }
    final txRows = await txQuery.order('updated_at', ascending: true);

    final shopProfile = profileRows.isEmpty
        ? null
        : ShopProfile.fromMap(Map<String, dynamic>.from(profileRows.first));
    final customers = customerRows
        .map((r) => Customer.fromMap(Map<String, dynamic>.from(r)))
        .toList();
    final transactions = txRows
        .map((r) => LedgerTransaction.fromMap(Map<String, dynamic>.from(r)))
        .toList();

    var maxUpdatedAt = since?.toUtc() ?? DateTime.now().toUtc();
    if (shopProfile != null && shopProfile.updatedAt.isAfter(maxUpdatedAt)) {
      maxUpdatedAt = shopProfile.updatedAt;
    }
    for (final c in customers) {
      if (c.updatedAt.isAfter(maxUpdatedAt)) {
        maxUpdatedAt = c.updatedAt;
      }
    }
    for (final tx in transactions) {
      if (tx.updatedAt.isAfter(maxUpdatedAt)) {
        maxUpdatedAt = tx.updatedAt;
      }
    }

    return RemoteDelta(
      shopProfile: shopProfile,
      customers: customers,
      transactions: transactions,
      serverTimestamp: maxUpdatedAt,
    );
  }
}

class SupabaseSyncService {
  final DatabaseService databaseService;
  final SyncRemoteGateway remoteGateway;
  final String userId;
  final Future<bool> Function() _checkOnline;

  bool _isSyncing = false;

  SupabaseSyncService({
    required this.databaseService,
    required this.remoteGateway,
    required this.userId,
    Future<bool> Function()? checkOnline,
  }) : _checkOnline = checkOnline ?? _defaultCheckOnline;

  factory SupabaseSyncService.fromClient({
    required DatabaseService databaseService,
    required SupabaseClient client,
    required String userId,
    Future<bool> Function()? checkOnline,
  }) {
    return SupabaseSyncService(
      databaseService: databaseService,
      remoteGateway: SupabaseSyncGateway(client),
      userId: userId,
      checkOnline: checkOnline,
    );
  }

  static Future<bool> _defaultCheckOnline() async {
    final results = await Connectivity().checkConnectivity();
    return results.any((r) => r != ConnectivityResult.none);
  }

  Future<bool> isOnline() => _checkOnline();

  Future<SyncResult> syncNow() async {
    if (_isSyncing) {
      return const SyncResult(outcome: SyncOutcome.skipped);
    }
    _isSyncing = true;
    try {
      if (!await isOnline()) {
        return const SyncResult(outcome: SyncOutcome.offline);
      }

      // 1. Push pending local changes.
      final pending = await databaseService.getPendingSyncData();
      var pushedCount = 0;

      if (pending.shopProfile != null) {
        await remoteGateway.upsertShopProfile(
          userId: userId,
          profile: pending.shopProfile!,
        );
        pushedCount++;
      }

      if (pending.customers.isNotEmpty) {
        await remoteGateway.upsertCustomers(
          userId: userId,
          customers: pending.customers,
        );
        pushedCount += pending.customers.length;
      }

      if (pending.transactions.isNotEmpty) {
        final remoteTxs = <LedgerTransaction>[];
        for (final tx in pending.transactions) {
          var remoteTx = tx;
          final localPhoto = tx.billPhotoPath;
          if (tx.deletedAt == null &&
              localPhoto != null &&
              localPhoto.trim().isNotEmpty &&
              !localPhoto.startsWith('$userId/')) {
            final uploadedPath = await remoteGateway.uploadBillPhoto(
              userId: userId,
              transactionId: tx.id,
              localFilePath: localPhoto,
            );
            if (uploadedPath != null) {
              remoteTx = tx.copyWith(billPhotoPath: uploadedPath);
            }
          }
          remoteTxs.add(remoteTx);
        }
        await remoteGateway.upsertTransactions(
          userId: userId,
          transactions: remoteTxs,
        );
        pushedCount += remoteTxs.length;
      }

      if (pushedCount > 0) {
        await databaseService.markSynced(
          shopProfileId: pending.shopProfile?.id,
          customerIds: pending.customers.map((c) => c.id).toList(),
          transactionIds: pending.transactions.map((t) => t.id).toList(),
        );
      }

      // 2. Pull remote delta since last_pulled_at.
      final lastPulledAt = await databaseService.getLastPulledAt();
      final delta = await remoteGateway.fetchDelta(
        userId: userId,
        since: lastPulledAt,
      );

      final pulledCount = (delta.shopProfile != null ? 1 : 0) +
          delta.customers.length +
          delta.transactions.length;

      if (pulledCount > 0) {
        await databaseService.applyRemoteDelta(
          shopProfile: delta.shopProfile,
          customers: delta.customers,
          transactions: delta.transactions,
        );
      }
      await databaseService.setLastPulledAt(delta.serverTimestamp);

      return SyncResult(
        outcome: SyncOutcome.synced,
        pushedCount: pushedCount,
        pulledCount: pulledCount,
      );
    } catch (e) {
      return SyncResult(
        outcome: SyncOutcome.failed,
        errorMessage: e.toString(),
      );
    } finally {
      _isSyncing = false;
    }
  }
}
