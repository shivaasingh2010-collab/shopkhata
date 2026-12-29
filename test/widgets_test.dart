import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shopkhata/models/customer.dart';
import 'package:shopkhata/models/ledger_transaction.dart';
import 'package:shopkhata/models/shop_profile.dart';
import 'package:shopkhata/services/database_service.dart';
import 'package:shopkhata/widgets/add_transaction_sheet.dart';
import 'package:shopkhata/widgets/upi_qr_sheet.dart';

void main() {
  final now = DateTime.utc(2026, 12, 29, 10, 0);
  final customer = Customer(
    id: 'c1',
    name: 'Vikram Singh',
    phone: '9876543210',
    creditLimit: 1000,
    netBalance: 800,
    createdAt: now,
    updatedAt: now,
  );
  final shop = ShopProfile(
    shopName: 'Gupta Kirana',
    ownerName: 'Manoj Gupta',
    mobile: '9876543210',
    upiId: 'gupta@okaxis',
    createdAt: now,
    updatedAt: now,
  );

  testWidgets('AddTransactionSheet shows payment modes, credit limit warning, and submits transaction', (tester) async {
    LedgerTransaction? submitted;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AddTransactionSheet(
              customer: customer,
              initialType: TransactionType.gave,
              onCheckCreditLimit: (amount) {
                final projected = customer.netBalance + amount;
                if (projected > customer.creditLimit!) {
                  return CreditLimitCheckResult(
                    level: CreditLimitLevel.exceeded,
                    projectedBalance: projected,
                    creditLimit: customer.creditLimit,
                    excessAmount: projected - customer.creditLimit!,
                  );
                }
                return CreditLimitCheckResult(
                  level: CreditLimitLevel.withinLimit,
                  projectedBalance: projected,
                  creditLimit: customer.creditLimit,
                  excessAmount: 0,
                );
              },
              onSubmit: (tx) async {
                submitted = tx;
              },
            ),
          ),
        ),
      ),
    );

    expect(find.text('Cash'), findsOneWidget);
    expect(find.text('UPI'), findsOneWidget);
    expect(find.text('Card'), findsOneWidget);
    expect(find.text('Bank'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('tx_amount_field')), '500');
    await tester.pump();

    expect(find.textContaining('Credit limit exceeded'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('tx_description_field')),
      'Wheat flour 10kg',
    );
    await tester.tap(find.text('UPI'));
    await tester.pump();

    await tester.tap(find.byKey(const Key('tx_submit_button')));
    await tester.pumpAndSettle();

    expect(submitted, isNotNull);
    expect(submitted!.amount, 500);
    expect(submitted!.type, TransactionType.gave);
    expect(submitted!.paymentMode, PaymentMode.upi);
    expect(submitted!.description, 'Wheat flour 10kg');
  });

  testWidgets('UpiQrSheet renders QR code, UPI ID, and pre-filled customer due amount', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: UpiQrSheet(shop: shop, customer: customer),
          ),
        ),
      ),
    );

    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.textContaining('gupta@okaxis'), findsOneWidget);
    expect(find.text('800'), findsOneWidget);
    expect(find.text('Open UPI App'), findsOneWidget);
  });
}
