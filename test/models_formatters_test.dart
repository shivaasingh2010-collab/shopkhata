import 'package:flutter_test/flutter_test.dart';
import 'package:shopkhata/models/customer.dart';
import 'package:shopkhata/models/ledger_transaction.dart';
import 'package:shopkhata/models/shop_profile.dart';
import 'package:shopkhata/utils/formatters.dart';

void main() {
  group('AppFormatters', () {
    test('formats Indian Rupees in en_IN numbering with zero decimals', () {
      expect(AppFormatters.formatInr(0), '₹0');
      expect(AppFormatters.formatInr(950), '₹950');
      expect(AppFormatters.formatInr(125000), '₹1,25,000');
      expect(AppFormatters.formatInr(10000000), '₹1,00,00,000');
      expect(AppFormatters.formatInr(-500), '-₹500');
    });

    test('formats dates as DD/MM/YYYY and date keys as YYYY-MM-DD', () {
      final date = DateTime(2026, 12, 29, 15, 45);
      expect(AppFormatters.formatDate(date), '29/12/2026');
      expect(AppFormatters.dateKey(date), '2026-12-29');
      expect(AppFormatters.dateKey(DateTime(2026, 1, 5)), '2026-01-05');
    });

    test('normalizes Indian phone numbers to 91XXXXXXXXXX or null', () {
      expect(
        AppFormatters.normalizeIndianPhone('+91 98765-43210'),
        '919876543210',
      );
      expect(
        AppFormatters.normalizeIndianPhone('09876543210'),
        '919876543210',
      );
      expect(
        AppFormatters.normalizeIndianPhone('9876543210'),
        '919876543210',
      );
      expect(
        AppFormatters.normalizeIndianPhone('919876543210'),
        '919876543210',
      );
      expect(AppFormatters.normalizeIndianPhone('12345'), isNull);
      expect(AppFormatters.normalizeIndianPhone(''), isNull);
      expect(AppFormatters.normalizeIndianPhone('98765432101'), isNull);
      expect(AppFormatters.normalizeIndianPhone('0000000000'), isNull);
      expect(AppFormatters.normalizeIndianPhone('1234567890'), isNull);
      expect(
        AppFormatters.normalizeIndianPhone('6123456789'),
        '916123456789',
      );
    });

    test('validates UPI IDs consistently', () {
      expect(AppFormatters.validateUpiId(''), isNull);
      expect(AppFormatters.validateUpiId('sharma@okaxis'), isNull);
      expect(AppFormatters.validateUpiId('bad upi@okaxis'), isNotNull);
      expect(AppFormatters.validateUpiId('invalidupi'), isNotNull);
      expect(AppFormatters.validateUpiId('@okaxis'), isNotNull);
    });

    test('generates unique prefixed IDs', () {
      final id1 = AppFormatters.generateId('cust');
      final id2 = AppFormatters.generateId('cust');
      expect(id1, startsWith('cust_'));
      expect(id2, startsWith('cust_'));
      expect(id1, isNot(equals(id2)));
    });
  });

  group('Core models serialization', () {
    test('ShopProfile round-trips through toMap and fromMap', () {
      final now = DateTime.utc(2026, 12, 29, 10, 30);
      final profile = ShopProfile(
        id: 'default',
        shopName: 'Sharma Kirana Store',
        ownerName: 'Rajesh Sharma',
        mobile: '9876543210',
        upiId: 'sharma@okaxis',
        biometricLockEnabled: true,
        createdAt: now,
        updatedAt: now,
      );

      final map = profile.toMap();
      expect(map['biometric_lock_enabled'], 1);

      final decoded = ShopProfile.fromMap(map);
      expect(decoded.id, 'default');
      expect(decoded.shopName, 'Sharma Kirana Store');
      expect(decoded.ownerName, 'Rajesh Sharma');
      expect(decoded.mobile, '9876543210');
      expect(decoded.upiId, 'sharma@okaxis');
      expect(decoded.biometricLockEnabled, isTrue);
      expect(decoded.createdAt, now);
      expect(decoded.updatedAt, now);
    });

    test('Customer round-trips through toMap and fromMap including nullable limit', () {
      final now = DateTime.utc(2026, 12, 29, 11, 0);
      final customer = Customer(
        id: 'cust_1',
        name: 'Amit Verma',
        phone: '9811122233',
        creditLimit: 5000,
        createdAt: now,
        updatedAt: now,
      );

      final decoded = Customer.fromMap(customer.toMap());
      expect(decoded.id, 'cust_1');
      expect(decoded.name, 'Amit Verma');
      expect(decoded.phone, '9811122233');
      expect(decoded.creditLimit, 5000);
      expect(decoded.netBalance, 0);
      expect(decoded.dueStatus, DueStatus.settled);

      final noLimit = Customer.fromMap(
        customer.copyWith(clearCreditLimit: true).toMap(),
      );
      expect(noLimit.creditLimit, isNull);
    });

    test('LedgerTransaction round-trips through toMap and fromMap', () {
      final created = DateTime.utc(2026, 12, 29, 12, 0);
      final due = DateTime(2027, 1, 5);
      final tx = LedgerTransaction(
        id: 'tx_1',
        customerId: 'cust_1',
        type: TransactionType.gave,
        amount: 2500,
        description: 'Rice & Sugar bag',
        paymentMode: PaymentMode.upi,
        dueDate: due,
        billPhotoPath: '/data/bill_1.jpg',
        createdAt: created,
        updatedAt: created,
      );

      final map = tx.toMap();
      expect(map['type'], 'gave');
      expect(map['payment_mode'], 'upi');
      expect(map['due_date'], '2027-01-05');

      final decoded = LedgerTransaction.fromMap(map);
      expect(decoded.id, 'tx_1');
      expect(decoded.customerId, 'cust_1');
      expect(decoded.type, TransactionType.gave);
      expect(decoded.amount, 2500);
      expect(decoded.description, 'Rice & Sugar bag');
      expect(decoded.paymentMode, PaymentMode.upi);
      expect(decoded.dueDate, due);
      expect(decoded.billPhotoPath, '/data/bill_1.jpg');
    });
  });
}
