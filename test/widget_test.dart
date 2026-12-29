import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shopkhata/main.dart';
import 'package:shopkhata/models/shop_profile.dart';
import 'package:shopkhata/providers/ledger_provider.dart';
import 'package:shopkhata/services/database_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  late Directory tempDir;
  late DatabaseService dbService;
  late LedgerProvider provider;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('shopkhata_app_test_');
    dbService = DatabaseService(
      factory: databaseFactoryFfiNoIsolate,
      dbPath: '${tempDir.path}/shopkhata.db',
      backupDirPath: '${tempDir.path}/backups',
      photosDirPath: '${tempDir.path}/bill_photos',
    );
    provider = LedgerProvider(databaseService: dbService);
    await provider.initialize();
  });

  tearDown(() async {
    await dbService.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets('ShopKhataApp routes from AuthScreen to OnboardingScreen then DashboardScreen on guest setup', (tester) async {
    await tester.pumpWidget(ShopKhataApp(provider: provider));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('auth_guest_button')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('auth_guest_button')));
    await tester.tap(find.byKey(const Key('auth_guest_button')));
    await tester.pumpAndSettle();

    expect(find.text('Shop Setup'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('onboarding_shop_name')),
      'Bansal Mart',
    );
    await tester.enterText(
      find.byKey(const Key('onboarding_owner_name')),
      'Nitin Bansal',
    );
    await tester.enterText(
      find.byKey(const Key('onboarding_mobile')),
      '9876543210',
    );
    await tester.ensureVisible(find.byKey(const Key('onboarding_submit_btn')));
    await tester.tap(find.byKey(const Key('onboarding_submit_btn')));
    await tester.pumpAndSettle();

    expect(find.text('Bansal Mart'), findsOneWidget);
    expect(find.text('Total Receivable'), findsOneWidget);
    expect(find.text('Total Payable'), findsOneWidget);
    expect(find.byKey(const Key('dashboard_signin_button')), findsOneWidget);
  });

  testWidgets('ShopKhataApp shows LockScreen when biometric lock is enabled', (tester) async {
    final now = DateTime.utc(2026, 12, 29, 9, 0);
    await provider.saveShopProfile(
      ShopProfile(
        shopName: 'Locked Store',
        ownerName: 'Owner',
        mobile: '9876543210',
        upiId: 'locked@upi',
        biometricLockEnabled: true,
        createdAt: now,
        updatedAt: now,
      ),
    );
    final lockedProvider = LedgerProvider(databaseService: dbService);
    await tester.runAsync(() => lockedProvider.initialize());

    await tester.pumpWidget(ShopKhataApp(provider: lockedProvider));
    await tester.pumpAndSettle();

    expect(find.text('Locked Store').hitTestable(), findsOneWidget);
    expect(find.text('Unlock with Fingerprint / PIN'), findsOneWidget);
    expect(find.text('Total Receivable').hitTestable(), findsNothing);
  });

  testWidgets('ShopKhataApp overlays LockScreen above pushed CustomerLedgerScreen when locked', (tester) async {
    final now = DateTime.utc(2026, 12, 29, 9, 0);
    await provider.saveShopProfile(
      ShopProfile(
        shopName: 'Guarded Store',
        ownerName: 'Owner',
        mobile: '9876543210',
        upiId: 'guarded@upi',
        biometricLockEnabled: true,
        createdAt: now,
        updatedAt: now,
      ),
    );
    await provider.addOrUpdateCustomer(
      name: 'Secret Customer',
      phone: '9811111111',
    );
    // Simulate unlocked active session
    await tester.pumpWidget(ShopKhataApp(provider: provider));
    await tester.pumpAndSettle();

    // Navigate into CustomerLedgerScreen
    await tester.tap(find.text('Secret Customer'));
    await tester.pumpAndSettle();
    expect(find.text('YOU GAVE ₹'), findsOneWidget);

    // Lock the provider (e.g. after background inactivity)
    provider.lockIfEnabled();
    await tester.pumpAndSettle();

    expect(find.text('Unlock with Fingerprint / PIN'), findsOneWidget);
    expect(find.text('YOU GAVE ₹').hitTestable(), findsNothing);
  });
}
