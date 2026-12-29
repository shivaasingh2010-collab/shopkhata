enum DueStatus { settled, open, dueToday, overdue, payable }

enum CreditLimitLevel { none, withinLimit, approaching, exceeded }

class Customer {
  final String id;
  final String name;
  final String phone;
  final int? creditLimit;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String syncStatus;
  final DateTime? deletedAt;

  // Derived ledger properties computed from chronological transactions.
  final int netBalance;
  final int totalGave;
  final int totalGot;
  final DateTime? nextDueDate;
  final DueStatus dueStatus;
  final DateTime? lastTransactionAt;

  const Customer({
    required this.id,
    required this.name,
    required this.phone,
    this.creditLimit,
    required this.createdAt,
    required this.updatedAt,
    this.syncStatus = 'pending',
    this.deletedAt,
    this.netBalance = 0,
    this.totalGave = 0,
    this.totalGot = 0,
    this.nextDueDate,
    this.dueStatus = DueStatus.settled,
    this.lastTransactionAt,
  });

  String get initials {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  Customer copyWith({
    String? id,
    String? name,
    String? phone,
    int? creditLimit,
    bool clearCreditLimit = false,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? syncStatus,
    DateTime? deletedAt,
    bool clearDeletedAt = false,
    int? netBalance,
    int? totalGave,
    int? totalGot,
    DateTime? nextDueDate,
    bool clearNextDueDate = false,
    DueStatus? dueStatus,
    DateTime? lastTransactionAt,
    bool clearLastTransactionAt = false,
  }) {
    return Customer(
      id: id ?? this.id,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      creditLimit: clearCreditLimit ? null : (creditLimit ?? this.creditLimit),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      syncStatus: syncStatus ?? this.syncStatus,
      deletedAt: clearDeletedAt ? null : (deletedAt ?? this.deletedAt),
      netBalance: netBalance ?? this.netBalance,
      totalGave: totalGave ?? this.totalGave,
      totalGot: totalGot ?? this.totalGot,
      nextDueDate: clearNextDueDate ? null : (nextDueDate ?? this.nextDueDate),
      dueStatus: dueStatus ?? this.dueStatus,
      lastTransactionAt: clearLastTransactionAt
          ? null
          : (lastTransactionAt ?? this.lastTransactionAt),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'phone': phone,
      'credit_limit': creditLimit,
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
      'sync_status': syncStatus,
      'deleted_at': deletedAt?.toUtc().toIso8601String(),
    };
  }

  factory Customer.fromMap(Map<String, dynamic> map) {
    final limitRaw = map['credit_limit'];
    final deletedRaw = map['deleted_at'] as String?;
    return Customer(
      id: map['id'] as String,
      name: map['name'] as String,
      phone: map['phone'] as String,
      creditLimit: limitRaw == null ? null : (limitRaw as num).toInt(),
      createdAt: DateTime.parse(map['created_at'] as String).toUtc(),
      updatedAt: DateTime.parse(map['updated_at'] as String).toUtc(),
      syncStatus: (map['sync_status'] as String?) ?? 'pending',
      deletedAt: deletedRaw == null ? null : DateTime.parse(deletedRaw).toUtc(),
    );
  }
}
