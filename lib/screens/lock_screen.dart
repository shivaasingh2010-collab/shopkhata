import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../providers/ledger_provider.dart';

class LockScreen extends StatefulWidget {
  const LockScreen({super.key});

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final provider = context.read<LedgerProvider>();
      if (provider.isBiometricAvailable) {
        provider.authenticateAppLock();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<LedgerProvider>();
    final theme = Theme.of(context);
    final shopName = provider.shopProfile?.shopName ?? 'ShopKhata';

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircleAvatar(
                    radius: 36,
                    backgroundColor: theme.colorScheme.primaryContainer,
                    foregroundColor: theme.colorScheme.onPrimaryContainer,
                    child: const Icon(Icons.lock_outline, size: 36),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    shopName,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Ledger is protected with Biometric / Device PIN lock.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: provider.isAuthenticating
                        ? null
                        : () => provider.authenticateAppLock(),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(54),
                    ),
                    icon: const Icon(Icons.fingerprint),
                    label: Text(
                      provider.isAuthenticating
                          ? 'Authenticating...'
                          : 'Unlock with Fingerprint / PIN',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
