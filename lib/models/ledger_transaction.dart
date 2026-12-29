import '../utils/formatters.dart';

enum TransactionType {
  gave,
  got;

  String get dbValue => name;

  String get label => switch (this) {
    TransactionType.gave => 'YOU GAVE',
    TransactionType.got => 'YOU GOT',
  };

  static TransactionType fromDbValue(String value) {
    return TransactionType.values.firstWhere(
      (e) => e.name == value,
      orElse: () => throw FormatException('Unknown transaction type: $value'),
    );
  }
}

enum PaymentMode {
  cash,
  upi,
  card,
  bank;

  String get dbValue => name;

  String get label => switch (this) {
    PaymentMode.cash => 'Cash',
    PaymentMode.upi => 'UPI',
    PaymentMode.card => 'Card',
    PaymentMode.bank => 'Bank',
  };

  static PaymentMode fromDbValue(String value) {
    return PaymentMode.values.firstWhere(
      (e) => e.name == value,
      orElse: () => throw FormatException('Unknown payment mode: $value'),
    );
  }
}

class LedgerTransaction {
  final String id;
  final String customerId;
  final TransactionType type;
  final int amount;
  final String description;
  final PaymentMode paymentMode;
  final DateTime? dueDate;
  final String? billPhotoPath;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String syncStatus;
  final DateTime? deletedAt;

  const LedgerTransaction({
    required this.id,
    required this.customerId,
    required this.type,
    required this.amount,
    this.description = '',
    this.paymentMode = PaymentMode.cash,
    this.dueDate,
    this.billPhotoPath,
    required this.createdAt,
    required this.updatedAt,
    this.syncStatus = 'pending',
    this.deletedAt,
  });

  LedgerTransaction copyWith({
    String? id,
    String? customerId,
    TransactionType? type,
    int? amount,
    String? description,
    PaymentMode? paymentMode,
    DateTime? dueDate,
    bool clearDueDate = false,
    String? billPhotoPath,
    bool clearBillPhotoPath = false,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? syncStatus,
    DateTime? deletedAt,
    bool clearDeletedAt = false,
  }) {
    return LedgerTransaction(
      id: id ?? this.id,
      customerId: customerId ?? this.customerId,
      type: type ?? this.type,
      amount: amount ?? this.amount,
      description: description ?? this.description,
      paymentMode: paymentMode ?? this.paymentMode,
      dueDate: clearDueDate ? null : (dueDate ?? this.dueDate),
      billPhotoPath: clearBillPhotoPath
          ? null
          : (billPhotoPath ?? this.billPhotoPath),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      syncStatus: syncStatus ?? this.syncStatus,
      deletedAt: clearDeletedAt ? null : (deletedAt ?? this.deletedAt),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'customer_id': customerId,
      'type': type.dbValue,
      'amount': amount,
      'description': description,
      'payment_mode': paymentMode.dbValue,
      'due_date': dueDate == null ? null : AppFormatters.dateKey(dueDate!),
      'bill_photo_path': billPhotoPath,
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
      'sync_status': syncStatus,
      'deleted_at': deletedAt?.toUtc().toIso8601String(),
    };
  }

  factory LedgerTransaction.fromMap(Map<String, dynamic> map) {
    final deletedRaw = map['deleted_at'] as String?;
    return LedgerTransaction(
      id: map['id'] as String,
      customerId: map['customer_id'] as String,
      type: TransactionType.fromDbValue(map['type'] as String),
      amount: (map['amount'] as num).toInt(),
      description: (map['description'] as String?) ?? '',
      paymentMode: PaymentMode.fromDbValue(
        (map['payment_mode'] as String?) ?? 'cash',
      ),
      dueDate: AppFormatters.parseDateKey(map['due_date'] as String?),
      billPhotoPath: map['bill_photo_path'] as String?,
      createdAt: DateTime.parse(map['created_at'] as String).toUtc(),
      updatedAt: DateTime.parse(map['updated_at'] as String).toUtc(),
      syncStatus: (map['sync_status'] as String?) ?? 'pending',
      deletedAt: deletedRaw == null ? null : DateTime.parse(deletedRaw).toUtc(),
    );
  }
}
