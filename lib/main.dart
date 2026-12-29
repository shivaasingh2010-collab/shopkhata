import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'providers/ledger_provider.dart';
import 'screens/auth_screen.dart';
import 'screens/dashboard_screen.dart';
import 'screens/lock_screen.dart';
import 'screens/onboarding_screen.dart';
import 'services/auth_service.dart';
import 'services/database_service.dart';
import 'utils/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await AuthService().initializeFromSavedConfig();
  } catch (_) {
    // Offline or unconfigured Supabase should not block app startup.
  }
  runApp(const ShopKhataApp());
}

class ShopKhataApp extends StatefulWidget {
  final DatabaseService? databaseService;
  final LocalAuthentication? localAuth;
  final LedgerProvider? provider;

  const ShopKhataApp({
    super.key,
    this.databaseService,
    this.localAuth,
    this.provider,
  });

  @override
  State<ShopKhataApp> createState() => _ShopKhataAppState();
}

class _ShopKhataAppState extends State<ShopKhataApp>
    with WidgetsBindingObserver {
  late final LedgerProvider _provider;
  late final bool _ownsProvider;
  DateTime? _pausedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ownsProvider = widget.provider == null;
    _provider =
        widget.provider ??
        LedgerProvider(
          databaseService: widget.databaseService ?? DatabaseService(),
          localAuth: widget.localAuth,
        );
    if (!_provider.isInitialized) {
      _provider.initialize();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _pausedAt = DateTime.now();
    } else if (state == AppLifecycleState.resumed && _pausedAt != null) {
      final elapsed = DateTime.now().difference(_pausedAt!);
      _pausedAt = null;
      if (elapsed >= const Duration(minutes: 2)) {
        _provider.lockIfEnabled();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_ownsProvider) {
      _provider.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<LedgerProvider>.value(
      value: _provider,
      child: MaterialApp(
        title: 'ShopKhata',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: ThemeMode.system,
        builder: (context, child) {
          final locked = context.select<LedgerProvider, bool>(
            (p) => p.isInitialized && p.isLocked,
          );
          return Stack(
            children: [
              if (child != null)
                AbsorbPointer(
                  absorbing: locked,
                  child: ExcludeSemantics(
                    excluding: locked,
                    child: child,
                  ),
                ),
              if (locked)
                const Positioned.fill(
                  child: PopScope(
                    canPop: false,
                    child: LockScreen(),
                  ),
                ),
            ],
          );
        },
        home: Consumer<LedgerProvider>(
          builder: (context, provider, _) {
            if (!provider.isInitialized) {
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            }
            if (provider.shouldShowAuthScreen) {
              return const AuthScreen();
            }
            if (!provider.hasShopProfile) {
              return const OnboardingScreen();
            }
            return const DashboardScreen();
          },
        ),
      ),
    );
  }
}
