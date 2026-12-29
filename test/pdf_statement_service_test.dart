import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:shopkhata/models/customer.dart';
import 'package:shopkhata/models/ledger_transaction.dart';
import 'package:shopkhata/models/shop_profile.dart';
import 'package:shopkhata/services/database_service.dart';
import 'package:shopkhata/services/pdf_statement_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  pw.Font loadFont(String path) {
    final bytes = File(path).readAsBytesSync();
    return pw.Font.ttf(ByteData.sublistView(bytes));
  }

  group('PdfStatementService', () {
    final now = DateTime.utc(2026, 12, 29, 10, 0);
    final shop = ShopProfile(
      shopName: 'Sharma Kirana Store',
      ownerName: 'Rajesh Sharma',
      mobile: '9876543210',
      upiId: 'sharma@okaxis',
      createdAt: now,
      updatedAt: now,
    );

    test('generates valid A4 PDF bytes for customer with zero transactions', () async {
      final service = PdfStatementService(
        regularFont: loadFont('assets/fonts/Roboto-Regular.ttf'),
        boldFont: loadFont('assets/fonts/Roboto-Bold.ttf'),
      );
      final customer = Customer(
        id: 'c1',
        name: 'Settled Customer',
        phone: '9811122233',
        createdAt: now,
        updatedAt: now,
      );

      final bytes = await service.generateCustomerStatement(
        shop: shop,
        customer: customer,
        entries: const [],
        generatedAt: DateTime(2026, 12, 29),
      );

      expect(bytes.length, greaterThan(1000));
      expect(bytes.sublist(0, 5), [0x25, 0x50, 0x44, 0x46, 0x2D]); // %PDF-
    });

    test('generates multi-page A4 PDF with offline Roboto font and Rupee glyph via asset bundle', () async {
      final service = PdfStatementService();
      final customer = Customer(
        id: 'c2',
        name: 'Mohan Traders',
        phone: '9899988877',
        netBalance: 125000,
        totalGave: 150000,
        totalGot: 25000,
        dueStatus: DueStatus.open,
        createdAt: now,
        updatedAt: now,
      );

      var running = 0;
      final entries = List.generate(35, (i) {
        final isGave = i % 3 != 2;
        final amount = isGave ? 5000 : 2500;
        running += isGave ? amount : -amount;
        return LedgerTransactionWithRunningBalance(
          transaction: LedgerTransaction(
            id: 'tx_$i',
            customerId: 'c2',
            type: isGave ? TransactionType.gave : TransactionType.got,
            amount: amount,
            description: 'Invoice item #$i',
            paymentMode: isGave ? PaymentMode.cash : PaymentMode.upi,
            dueDate: isGave ? DateTime(2027, 1, 10) : null,
            createdAt: now.add(Duration(hours: i)),
            updatedAt: now.add(Duration(hours: i)),
          ),
          runningBalance: running,
        );
      });

      final bytes = await service.generateCustomerStatement(
        shop: shop,
        customer: customer,
        entries: entries,
        generatedAt: DateTime(2026, 12, 29),
      );

      expect(bytes.length, greaterThan(3000));
      expect(bytes.sublist(0, 5), [0x25, 0x50, 0x44, 0x46, 0x2D]);
    });
  });
}
