import 'package:flutter_test/flutter_test.dart';
import 'package:shopkhata/models/customer.dart';
import 'package:shopkhata/models/shop_profile.dart';
import 'package:shopkhata/services/whatsapp_upi_service.dart';

void main() {
  group('WhatsappUpiService', () {
    test('builds UPI deep link with %20 encoding and omits zero amount', () {
      final withAmount = WhatsappUpiService.buildUpiUri(
        upiId: 'sharma@okaxis',
        payeeName: 'Sharma Kirana Store',
        amountInr: 1250,
        transactionNote: 'Udhar payment',
      );
      expect(
        withAmount,
        'upi://pay?pa=sharma%40okaxis&pn=Sharma%20Kirana%20Store&am=1250&cu=INR&tn=Udhar%20payment',
      );
      expect(withAmount.contains('+'), isFalse);

      final zeroAmount = WhatsappUpiService.buildUpiUri(
        upiId: 'sharma@okaxis',
        payeeName: 'Sharma Kirana Store',
        amountInr: 0,
      );
      expect(zeroAmount.contains('am='), isFalse);
      expect(zeroAmount.contains('cu=INR'), isTrue);
    });

    test('builds bilingual English/Hindi reminder with formatted INR, due date, and UPI', () {
      final now = DateTime.utc(2026, 12, 29);
      final shop = ShopProfile(
        shopName: 'Sharma Kirana Store',
        ownerName: 'Rajesh Sharma',
        mobile: '9876543210',
        upiId: 'sharma@okaxis',
        createdAt: now,
        updatedAt: now,
      );
      final customer = Customer(
        id: 'c1',
        name: 'Amit Verma',
        phone: '9811122233',
        netBalance: 125000,
        nextDueDate: DateTime(2026, 12, 29),
        dueStatus: DueStatus.dueToday,
        createdAt: now,
        updatedAt: now,
      );

      final msg = WhatsappUpiService.buildBilingualReminderMessage(
        shop: shop,
        customer: customer,
      );

      expect(msg, contains('Sharma Kirana Store'));
      expect(msg, contains('Amit Verma'));
      expect(msg, contains('₹1,25,000'));
      expect(msg, contains('pending balance'));
      expect(msg, contains('बकाया राशि'));
      expect(msg, contains('29/12/2026'));
      expect(msg, contains('sharma@okaxis'));
    });

    test('builds WhatsApp wa.me URI and tel URI safely', () {
      final waUri = WhatsappUpiService.buildWhatsAppUri(
        phone: '+91 98765 43210',
        message: 'Hello Amit',
      );
      expect(waUri, isNotNull);
      expect(
        waUri.toString(),
        'https://wa.me/919876543210?text=Hello%20Amit',
      );

      expect(
        WhatsappUpiService.buildWhatsAppUri(phone: '123', message: 'Hi'),
        isNull,
      );

      final telUri = WhatsappUpiService.buildTelUri('+91 98765-43210');
      expect(telUri.toString(), 'tel:+919876543210');
    });
  });
}
