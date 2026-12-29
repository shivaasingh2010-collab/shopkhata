import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../providers/ledger_provider.dart';
import '../services/auth_service.dart';
import '../utils/app_theme.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _supabaseFormKey = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  late final TextEditingController _urlCtrl;
  late final TextEditingController _anonKeyCtrl;

  bool _isSignUp = false;
  bool _obscurePassword = true;
  bool _submitting = false;
  bool _savingSupabase = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    final config = context.read<LedgerProvider>().supabaseConfig;
    _urlCtrl = TextEditingController(text: config?.url ?? '');
    _anonKeyCtrl = TextEditingController(text: config?.anonKey ?? '');
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _urlCtrl.dispose();
    _anonKeyCtrl.dispose();
    super.dispose();
  }

  String? _validateEmail(String? value) {
    final v = (value ?? '').trim();
    if (v.isEmpty) return 'Enter your email address';
    final emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
    if (!emailRegex.hasMatch(v)) return 'Enter a valid email address';
    return null;
  }

  String? _validatePassword(String? value) {
    final v = value ?? '';
    if (v.isEmpty) return 'Enter your password';
    if (v.length < 6) return 'Password must be at least 6 characters';
    return null;
  }

  Future<void> _submitAuth() async {
    if (_submitting) return;
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _submitting = true;
      _errorMessage = null;
    });

    final provider = context.read<LedgerProvider>();
    try {
      if (_isSignUp) {
        final user = await provider.signUpWithEmail(
          _emailCtrl.text.trim(),
          _passwordCtrl.text,
        );
        if (!mounted) return;
        if (!provider.isSignedIn && user != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Account created! Please check your email to verify, then sign in.',
              ),
            ),
          );
          setState(() => _isSignUp = false);
          return;
        }
      } else {
        await provider.signInWithEmail(
          _emailCtrl.text.trim(),
          _passwordCtrl.text,
        );
      }

      if (!mounted) return;

      if (provider.isSignedIn && provider.canImportGuestData) {
        await _promptImportGuestData(provider);
      }

      if (!mounted) return;
      if (provider.isSignedIn && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    } on AuthFailure catch (e) {
      if (mounted) {
        setState(() => _errorMessage = e.message);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = AuthService.friendlyErrorMessage(e));
      }
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  Future<void> _promptImportGuestData(LedgerProvider provider) async {
    final shouldImport = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Import Local Guest Ledger?'),
        content: const Text(
          'You have an existing offline ledger on this device. Would you like to import those customers and transactions into your cloud-isolated account?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Skip'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Import Now'),
          ),
        ],
      ),
    );
    if (shouldImport == true) {
      await provider.importGuestDataToCurrentUser();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Local guest ledger imported!')),
        );
      }
    }
  }

  Future<void> _sendPasswordReset() async {
    final email = _emailCtrl.text.trim();
    if (_validateEmail(email) != null) {
      setState(() {
        _errorMessage = 'Enter your email address above to reset your password.';
      });
      return;
    }

    setState(() {
      _submitting = true;
      _errorMessage = null;
    });

    try {
      await context.read<LedgerProvider>().sendPasswordReset(email);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Password reset email sent to $email')),
        );
      }
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _errorMessage = e.message);
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = AuthService.friendlyErrorMessage(e));
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _saveSupabaseConfig() async {
    if (_savingSupabase) return;
    if (!_supabaseFormKey.currentState!.validate()) return;

    setState(() {
      _savingSupabase = true;
      _errorMessage = null;
    });

    try {
      await context.read<LedgerProvider>().configureSupabase(
        _urlCtrl.text.trim(),
        _anonKeyCtrl.text.trim(),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Cloud server configured')),
        );
      }
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _errorMessage = e.message);
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = AuthService.friendlyErrorMessage(e));
      }
    } finally {
      if (mounted) setState(() => _savingSupabase = false);
    }
  }

  Future<void> _continueOffline() async {
    await context.read<LedgerProvider>().continueAsGuest();
    if (mounted && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<LedgerProvider>();
    final theme = Theme.of(context);
    final palette = LedgerPalette.of(context);

    return Scaffold(
      appBar: Navigator.of(context).canPop()
          ? AppBar(title: const Text('Account & Cloud Sync'))
          : null,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(
                          Icons.menu_book_rounded,
                          color: theme.colorScheme.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'ShopKhata',
                              style: theme.textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              'Cloud-synced Udhar Ledger',
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  SegmentedButton<bool>(
                    key: const Key('auth_mode_toggle'),
                    segments: const [
                      ButtonSegment<bool>(
                        value: false,
                        label: Text('Sign In'),
                        icon: Icon(Icons.login),
                      ),
                      ButtonSegment<bool>(
                        value: true,
                        label: Text('Create Account'),
                        icon: Icon(Icons.person_add_outlined),
                      ),
                    ],
                    selected: {_isSignUp},
                    onSelectionChanged: (selection) {
                      setState(() {
                        _isSignUp = selection.first;
                        _errorMessage = null;
                      });
                    },
                  ),
                  const SizedBox(height: 16),
                  if (_errorMessage != null) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: palette.gaveContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.error_outline,
                            color: palette.onGaveContainer,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _errorMessage!,
                              style: TextStyle(color: palette.onGaveContainer),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextFormField(
                              key: const Key('auth_email_field'),
                              controller: _emailCtrl,
                              keyboardType: TextInputType.emailAddress,
                              autofillHints: const [AutofillHints.email],
                              decoration: const InputDecoration(
                                labelText: 'Email Address',
                                hintText: 'owner@shopkhata.in',
                                prefixIcon: Icon(Icons.email_outlined),
                              ),
                              validator: _validateEmail,
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              key: const Key('auth_password_field'),
                              controller: _passwordCtrl,
                              obscureText: _obscurePassword,
                              autofillHints: _isSignUp
                                  ? const [AutofillHints.newPassword]
                                  : const [AutofillHints.password],
                              decoration: InputDecoration(
                                labelText: 'Password',
                                prefixIcon: const Icon(Icons.lock_outline),
                                suffixIcon: IconButton(
                                  tooltip: _obscurePassword
                                      ? 'Show password'
                                      : 'Hide password',
                                  onPressed: () {
                                    setState(() {
                                      _obscurePassword = !_obscurePassword;
                                    });
                                  },
                                  icon: Icon(
                                    _obscurePassword
                                        ? Icons.visibility_outlined
                                        : Icons.visibility_off_outlined,
                                  ),
                                ),
                              ),
                              validator: _validatePassword,
                            ),
                            if (!_isSignUp) ...[
                              const SizedBox(height: 4),
                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton(
                                  key: const Key('auth_forgot_password_button'),
                                  onPressed: _submitting
                                      ? null
                                      : _sendPasswordReset,
                                  child: const Text('Forgot Password?'),
                                ),
                              ),
                            ] else
                              const SizedBox(height: 16),
                            FilledButton(
                              key: const Key('auth_submit_button'),
                              onPressed: _submitting ? null : _submitAuth,
                              style: FilledButton.styleFrom(
                                minimumSize: const Size.fromHeight(48),
                              ),
                              child: _submitting
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : Text(
                                      _isSignUp ? 'Create Account' : 'Sign In',
                                    ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Card(
                    child: ExpansionTile(
                      key: const Key('auth_supabase_expansion'),
                      leading: Icon(
                        provider.isSupabaseConfigured
                            ? Icons.cloud_done_outlined
                            : Icons.cloud_queue_outlined,
                        color: provider.isSupabaseConfigured
                            ? palette.gotGreen
                            : theme.colorScheme.primary,
                      ),
                      title: const Text(
                        'Cloud Server Settings (Supabase)',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        provider.isSupabaseConfigured
                            ? 'Configured'
                            : 'Optional — enter project URL & anon key',
                        style: theme.textTheme.bodySmall,
                      ),
                      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      children: [
                        Form(
                          key: _supabaseFormKey,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              TextFormField(
                                key: const Key('auth_supabase_url_field'),
                                controller: _urlCtrl,
                                keyboardType: TextInputType.url,
                                decoration: const InputDecoration(
                                  labelText: 'Supabase URL',
                                  hintText: 'https://xyz.supabase.co',
                                  prefixIcon: Icon(Icons.link),
                                ),
                                validator: (v) {
                                  final raw = (v ?? '').trim();
                                  final uri = Uri.tryParse(raw);
                                  if (raw.isEmpty ||
                                      uri == null ||
                                      !uri.hasScheme ||
                                      uri.host.isEmpty) {
                                    return 'Enter a valid https:// Supabase URL';
                                  }
                                  return null;
                                },
                              ),
                              const SizedBox(height: 10),
                              TextFormField(
                                key: const Key('auth_supabase_key_field'),
                                controller: _anonKeyCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Supabase Anon Key',
                                  prefixIcon: Icon(Icons.vpn_key_outlined),
                                ),
                                validator: (v) =>
                                    (v == null || v.trim().isEmpty)
                                        ? 'Enter Supabase anon key'
                                        : null,
                              ),
                              const SizedBox(height: 12),
                              FilledButton.tonal(
                                key: const Key('auth_supabase_save_button'),
                                onPressed: _savingSupabase
                                    ? null
                                    : _saveSupabaseConfig,
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size.fromHeight(48),
                                ),
                                child: const Text('Save Cloud Settings'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    key: const Key('auth_guest_button'),
                    onPressed: _submitting ? null : _continueOffline,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                    icon: const Icon(Icons.phonelink_off_outlined),
                    label: const Text('Continue Offline (Guest Ledger)'),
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
