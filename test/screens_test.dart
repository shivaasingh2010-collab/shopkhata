import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shopkhata/models/ledger_transaction.dart';
import 'package:shopkhata/models/shop_profile.dart';
import 'package:shopkhata/providers/ledger_provider.dart';
import 'package:shopkhata/screens/customer_ledger_screen.dart';
import 'package:shopkhata/screens/dashboard_screen.dart';
import 'package:shopkhata/screens/onboarding_screen.dart';
import 'package:shopkhata/screens/settings_screen.dart';
import 'package:shopkhata/services/database_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  late Directory tempDir;
  late DatabaseService dbService;
  late LedgerProvider provider;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('shopkhata_screen_test_');
    dbService = DatabaseService(
      factory: databaseFactoryFfiNoIsolate,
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

  Widget wrapWithProvider(Widget child) {
    return ChangeNotifierProvider<LedgerProvider>.value(
      value: provider,
      child: MaterialApp(home: child),
    );
  }

  testWidgets('OnboardingScreen validates fields and saves ShopProfile', (tester) async {
    await tester.pumpWidget(wrapWithProvider(const OnboardingScreen()));

    await tester.tap(find.byKey(const Key('onboarding_submit_btn')));
    await tester.pump();
    expect(find.text('Enter shop name'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('onboarding_shop_name')),
      'Verma Electronics',
    );
    await tester.enterText(
      find.byKey(const Key('onboarding_owner_name')),
      'Alok Verma',
    );
    await tester.enterText(
      find.byKey(const Key('onboarding_mobile')),
      '9876543210',
    );
    await tester.enterText(
      find.byKey(const Key('onboarding_upi')),
      'verma@okaxis',
    );

    await tester.ensureVisible(find.byKey(const Key('onboarding_submit_btn')));
    await tester.tap(find.byKey(const Key('onboarding_submit_btn')));
    await tester.pumpAndSettle();

    expect(provider.hasShopProfile, isTrue);
    expect(provider.shopProfile!.shopName, 'Verma Electronics');
    expect(provider.shopProfile!.upiId, 'verma@okaxis');
  });

  testWidgets('DashboardScreen displays summary totals, filters, and search results', (tester) async {
    final now = DateTime.utc(2026, 12, 29, 9, 0);
    await provider.saveShopProfile(
      ShopProfile(
        shopName: 'Sharma Kirana',
        ownerName: 'Rajesh Sharma',
        mobile: '9876543210',
        upiId: 'sharma@okaxis',
        createdAt: now,
        updatedAt: now,
      ),
    );
    final overdueCust = await provider.addOrUpdateCustomer(
      name: 'Ramesh Overdue',
      phone: '9811111111',
      creditLimit: 5000,
    );
    final payableCust = await provider.addOrUpdateCustomer(
      name: 'Sita Advance',
      phone: '9822222222',
    );
    await provider.addTransaction(
      LedgerTransaction(
        id: 'tx1',
        customerId: overdueCust.id,
        type: TransactionType.gave,
        amount: 2500,
        dueDate: DateTime(2026, 12, 20),
        createdAt: now,
        updatedAt: now,
      ),
    );
    await provider.addTransaction(
      LedgerTransaction(
        id: 'tx2',
        customerId: payableCust.id,
        type: TransactionType.got,
        amount: 600,
        createdAt: now,
        updatedAt: now,
      ),
    );

    await tester.pumpWidget(wrapWithProvider(const DashboardScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Total Receivable'), findsOneWidget);
    expect(find.text('Total Payable'), findsOneWidget);
    expect(find.text('Overdue Today'), findsOneWidget);
    expect(find.text('₹2,500'), findsWidgets);
    expect(find.text('₹600'), findsWidgets);
    expect(find.text('Ramesh Overdue'), findsOneWidget);
    expect(find.text('Sita Advance'), findsOneWidget);

    await tester.tap(find.text('Overdue'));
    await tester.pumpAndSettle();
    expect(find.text('Ramesh Overdue'), findsOneWidget);
    expect(find.text('Sita Advance'), findsNothing);

    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('dashboard_search_field')), 'Sita');
    await tester.pumpAndSettle();
    expect(find.text('Sita Advance'), findsOneWidget);
    expect(find.text('Ramesh Overdue'), findsNothing);
  });

  testWidgets('CustomerLedgerScreen shows credit bar, running balance entries, and bottom actions', (tester) async {
    final now = DateTime.utc(2026, 12, 29, 9, 0);
    await provider.saveShopProfile(
      ShopProfile(
        shopName: 'Sharma Kirana',
        ownerName: 'Rajesh Sharma',
        mobile: '9876543210',
        upiId: 'sharma@okaxis',
        createdAt: now,
        updatedAt: now,
      ),
    );
    final cust = await provider.addOrUpdateCustomer(
      name: 'Kiran Store',
      phone: '9899988877',
      creditLimit: 2000,
    );
    await provider.addTransaction(
      LedgerTransaction(
        id: 't1',
        customerId: cust.id,
        type: TransactionType.gave,
        amount: 1500,
        description: 'Oil tin',
        createdAt: now,
        updatedAt: now,
      ),
    );

    await tester.pumpWidget(
      wrapWithProvider(CustomerLedgerScreen(customerId: cust.id)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Kiran Store'), findsOneWidget);
    expect(find.text('Oil tin'), findsOneWidget);
    expect(find.textContaining('Bal: ₹1,500'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text('WhatsApp'), findsOneWidget);
    expect(find.text('UPI QR'), findsOneWidget);
    expect(find.text('YOU GAVE ₹'), findsOneWidget);
    expect(find.text('YOU GOT ₹'), findsOneWidget);
  });

  testWidgets('SettingsScreen displays shop profile form, biometric toggle, and backup actions', (tester) async {
    final now = DateTime.utc(2026, 12, 29, 9, 0);
    await provider.saveShopProfile(
      ShopProfile(
        shopName: 'Sharma Kirana',
        ownerName: 'Rajesh Sharma',
        mobile: '9876543210',
        upiId: 'sharma@okaxis',
        createdAt: now,
        updatedAt: now,
      ),
    );

    await tester.pumpWidget(wrapWithProvider(const SettingsScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Sharma Kirana'), findsOneWidget);
    expect(find.textContaining('Biometric'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Paste JSON to Restore'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Paste JSON to Restore'));
    await tester.pumpAndSettle();
    expect(find.text('Export & Share JSON Backup'), findsOneWidget);
    expect(find.text('Paste JSON to Restore'), findsOneWidget);

    await tester.tap(find.text('Paste JSON to Restore'));
    await tester.pumpAndSettle();
    expect(find.text('Restore from JSON'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Restore from JSON'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('CustomerLedgerScreen edits customer safely and fits 360dp width at 1.3x text scale', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final now = DateTime.utc(2026, 12, 29, 9, 0);
    await provider.saveShopProfile(
      ShopProfile(
        shopName: 'Sharma Kirana',
        ownerName: 'Rajesh Sharma',
        mobile: '9876543210',
        upiId: 'sharma@okaxis',
        createdAt: now,
        updatedAt: now,
      ),
    );
    final cust = await provider.addOrUpdateCustomer(
      name: 'Bhardwaj General Suppliers',
      phone: '9899988877',
      creditLimit: 100000,
    );
    await provider.addTransaction(
      LedgerTransaction(
        id: 't_wide',
        customerId: cust.id,
        type: TransactionType.gave,
        amount: 125000,
        description: 'Monthly groceries bulk stock',
        paymentMode: PaymentMode.bank,
        dueDate: DateTime(2026, 12, 20),
        createdAt: now,
        updatedAt: now,
      ),
    );

    await tester.pumpWidget(
      ChangeNotifierProvider<LedgerProvider>.value(
        value: provider,
        child: MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
            child: CustomerLedgerScreen(customerId: cust.id),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit Customer / Limit'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(provider.findCustomerInMemory(cust.id)!.netBalance, 125000);
  });
}
