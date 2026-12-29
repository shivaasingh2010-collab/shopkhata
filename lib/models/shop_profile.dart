class ShopProfile {
  final String id;
  final String shopName;
  final String ownerName;
  final String mobile;
  final String upiId;
  final bool biometricLockEnabled;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String syncStatus;

  const ShopProfile({
    this.id = 'default',
    required this.shopName,
    required this.ownerName,
    required this.mobile,
    required this.upiId,
    this.biometricLockEnabled = false,
    required this.createdAt,
    required this.updatedAt,
    this.syncStatus = 'pending',
  });

  ShopProfile copyWith({
    String? id,
    String? shopName,
    String? ownerName,
    String? mobile,
    String? upiId,
    bool? biometricLockEnabled,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? syncStatus,
  }) {
    return ShopProfile(
      id: id ?? this.id,
      shopName: shopName ?? this.shopName,
      ownerName: ownerName ?? this.ownerName,
      mobile: mobile ?? this.mobile,
      upiId: upiId ?? this.upiId,
      biometricLockEnabled: biometricLockEnabled ?? this.biometricLockEnabled,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      syncStatus: syncStatus ?? this.syncStatus,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'shop_name': shopName,
      'owner_name': ownerName,
      'mobile': mobile,
      'upi_id': upiId,
      'biometric_lock_enabled': biometricLockEnabled ? 1 : 0,
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
      'sync_status': syncStatus,
    };
  }

  factory ShopProfile.fromMap(Map<String, dynamic> map) {
    final lockRaw = map['biometric_lock_enabled'];
    final lockEnabled = lockRaw is bool ? lockRaw : (lockRaw as num? ?? 0) == 1;
    return ShopProfile(
      id: (map['id'] as String?) ?? 'default',
      shopName: map['shop_name'] as String,
      ownerName: map['owner_name'] as String,
      mobile: map['mobile'] as String,
      upiId: (map['upi_id'] as String?) ?? '',
      biometricLockEnabled: lockEnabled,
      createdAt: DateTime.parse(map['created_at'] as String).toUtc(),
      updatedAt: DateTime.parse(map['updated_at'] as String).toUtc(),
      syncStatus: (map['sync_status'] as String?) ?? 'pending',
    );
  }
}
