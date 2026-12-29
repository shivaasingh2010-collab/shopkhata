import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import '../providers/ledger_provider.dart';
import '../services/auth_service.dart';
import '../services/supabase_sync_service.dart';
import '../utils/app_theme.dart';
import '../utils/formatters.dart';
import 'auth_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _shopCtrl;
  late final TextEditingController _ownerCtrl;
  late final TextEditingController _mobileCtrl;
  late final TextEditingController _upiCtrl;

  List<File> _backups = const [];
  bool _savingProfile = false;
  bool _workingBackup = false;

  @override
  void initState() {
    super.initState();
    final profile = context.read<LedgerProvider>().shopProfile;
    _shopCtrl = TextEditingController(text: profile?.shopName ?? '');
    _ownerCtrl = TextEditingController(text: profile?.ownerName ?? '');
    _mobileCtrl = TextEditingController(text: profile?.mobile ?? '');
    _upiCtrl = TextEditingController(text: profile?.upiId ?? '');
    _refreshBackups();
  }

  @override
  void dispose() {
    _shopCtrl.dispose();
    _ownerCtrl.dispose();
    _mobileCtrl.dispose();
    _upiCtrl.dispose();
    super.dispose();
  }

  Future<void> _refreshBackups() async {
    final files = await context.read<LedgerProvider>().listLocalBackups();
    if (mounted) {
      setState(() => _backups = files);
    }
  }

  Future<void> _saveProfile() async {
    if (_savingProfile) return;
    if (!_formKey.currentState!.validate()) return;
    final provider = context.read<LedgerProvider>();
    final current = provider.shopProfile;
    if (current == null) return;

    setState(() => _savingProfile = true);
    try {
      final updated = current.copyWith(
        shopName: _shopCtrl.text.trim(),
        ownerName: _ownerCtrl.text.trim(),
        mobile: _mobileCtrl.text.trim(),
        upiId: _upiCtrl.text.trim(),
        updatedAt: DateTime.now().toUtc(),
      );
      await provider.saveShopProfile(updated);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Shop profile updated')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _savingProfile = false);
      }
    }
  }

  Future<void> _onToggleLock(bool enabled) async {
    final provider = context.read<LedgerProvider>();
    try {
      final changed = await provider.toggleBiometricLock(enabled);
      if (!changed && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Authentication cancelled.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e')),
        );
      }
    }
  }

  Future<void> _exportAndShare() async {
    if (_workingBackup) return;
    setState(() => _workingBackup = true);
    try {
      final file = await context.read<LedgerProvider>().saveAndShareBackup();
      await _refreshBackups();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Backup saved: ${p.basename(file.path)}'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Backup export failed: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _workingBackup = false);
      }
    }
  }

  Future<void> _saveLocalOnly() async {
    if (_workingBackup) return;
    setState(() => _workingBackup = true);
    try {
      final file = await context.read<LedgerProvider>().saveLocalBackup();
      await _refreshBackups();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Snapshot saved: ${p.basename(file.path)}'),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _workingBackup = false);
      }
    }
  }

  Future<void> _confirmAndRestoreJson(String jsonContent) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Restore Backup?'),
        content: const Text(
          'This will replace your current customers and ledger transactions with the backup data.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      final provider = context.read<LedgerProvider>();
      await provider.restoreBackupJson(jsonContent);
      final profile = provider.shopProfile;
      if (profile != null && mounted) {
        _shopCtrl.text = profile.shopName;
        _ownerCtrl.text = profile.ownerName;
        _mobileCtrl.text = profile.mobile;
        _upiCtrl.text = profile.upiId;
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Ledger backup restored successfully!')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Restore failed: $e')),
        );
      }
    }
  }

  Future<void> _showPasteRestoreDialog() async {
    final submitted = await showDialog<String>(
      context: context,
      builder: (_) => const _PasteRestoreDialog(),
    );
    if (submitted != null && submitted.isNotEmpty) {
      await _confirmAndRestoreJson(submitted);
    }
  }

  Future<void> _syncNow() async {
    final provider = context.read<LedgerProvider>();
    final result = await provider.syncNow();
    if (!mounted) return;
    final message = switch (result.outcome) {
      SyncOutcome.synced =>
        'Synced (${result.pushedCount} pushed, ${result.pulledCount} pulled)',
      SyncOutcome.offline => 'Offline — changes queued locally',
      SyncOutcome.failed => result.errorMessage ?? 'Sync failed',
      SyncOutcome.skipped => 'Sync skipped',
    };
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _importGuestData() async {
    final provider = context.read<LedgerProvider>();
    await provider.importGuestDataToCurrentUser();
    if (!mounted) return;
    final profile = provider.shopProfile;
    if (profile != null) {
      _shopCtrl.text = profile.shopName;
      _ownerCtrl.text = profile.ownerName;
      _mobileCtrl.text = profile.mobile;
      _upiCtrl.text = profile.upiId;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Guest ledger imported to your account')),
    );
  }

  Future<void> _showSupabaseConfigDialog() async {
    final provider = context.read<LedgerProvider>();
    final result = await showDialog<({String url, String anonKey})>(
      context: context,
      builder: (_) => _SupabaseConfigDialog(
        initialUrl: provider.supabaseConfig?.url ?? '',
        initialAnonKey: provider.supabaseConfig?.anonKey ?? '',
      ),
    );
    if (result == null || !mounted) return;
    try {
      await provider.configureSupabase(result.url, result.anonKey);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Cloud server configured')),
        );
      }
    } on AuthFailure catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
      }
    }
  }

  Future<void> _handleSignOut() async {
    final provider = context.read<LedgerProvider>();
    final hasPending = await provider.hasPendingSyncChanges();
    if (!mounted) return;

    if (hasPending) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Unsynced Changes'),
          content: const Text(
            'You have local changes that have not been synced to the cloud yet. Signing out will switch away from this account DB until you sign back in. Continue?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Sign Out'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    await provider.signOut();
    if (mounted && Navigator.of(context).canPop()) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<LedgerProvider>();
    final profile = provider.shopProfile;
    final theme = Theme.of(context);
    final palette = LedgerPalette.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Settings & Backup')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            key: const Key('settings_account_card'),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        provider.isSignedIn
                            ? Icons.verified_user_outlined
                            : Icons.person_outline,
                        color: provider.isSignedIn
                            ? palette.gotGreen
                            : theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Account & Cloud Sync',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: provider.isSignedIn
                              ? palette.gotContainer
                              : theme.colorScheme.secondaryContainer,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          provider.isSignedIn
                              ? 'Isolated Cloud DB'
                              : 'Offline Guest Mode',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: provider.isSignedIn
                                ? palette.onGotContainer
                                : theme.colorScheme.onSecondaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (provider.isSignedIn) ...[
                    Text(
                      provider.currentUserEmail ?? 'Signed In',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      provider.lastSyncTime != null
                          ? 'Last synced: ${AppFormatters.formatDateTime(provider.lastSyncTime!.toLocal())}'
                          : 'Not synced yet',
                      style: theme.textTheme.bodySmall,
                    ),
                    if (provider.lastSyncError != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        provider.lastSyncError!,
                        style: TextStyle(
                          fontSize: 12,
                          color: palette.gaveRed,
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      key: const Key('settings_sync_now_button'),
                      onPressed: provider.isSyncing ? null : _syncNow,
                      icon: provider.isSyncing
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.sync),
                      label: Text(
                        provider.isSyncing ? 'Syncing...' : 'Sync Now',
                      ),
                    ),
                    if (provider.canImportGuestData) ...[
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        key: const Key('settings_import_guest_button'),
                        onPressed: _importGuestData,
                        icon: const Icon(Icons.drive_file_move_outlined),
                        label: const Text('Import Guest Data'),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            key: const Key('settings_configure_supabase_button'),
                            onPressed: _showSupabaseConfigDialog,
                            icon: const Icon(Icons.cloud_outlined, size: 18),
                            label: const Text('Configure Supabase'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            key: const Key('settings_sign_out_button'),
                            onPressed: _handleSignOut,
                            icon: const Icon(Icons.logout, size: 18),
                            label: const Text('Sign Out'),
                          ),
                        ),
                      ],
                    ),
                  ] else ...[
                    Text(
                      'Data is stored only on this device. Sign in to enable per-user cloud isolation and multi-device backup.',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      key: const Key('settings_sign_in_button'),
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const AuthScreen(),
                          ),
                        );
                      },
                      icon: const Icon(Icons.login),
                      label: const Text('Sign In / Create Account'),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      key: const Key('settings_configure_supabase_button'),
                      onPressed: _showSupabaseConfigDialog,
                      icon: const Icon(Icons.cloud_outlined),
                      label: const Text('Configure Supabase'),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Shop Profile',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _shopCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Shop Name *',
                        prefixIcon: Icon(Icons.storefront_outlined),
                      ),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty)
                              ? 'Enter shop name'
                              : null,
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _ownerCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Owner Name *',
                        prefixIcon: Icon(Icons.person_outline),
                      ),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty)
                              ? 'Enter owner name'
                              : null,
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _mobileCtrl,
                      keyboardType: TextInputType.phone,
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9+\- ]')),
                      ],
                      decoration: const InputDecoration(
                        labelText: 'Mobile Number *',
                        prefixIcon: Icon(Icons.phone_outlined),
                      ),
                      validator: (v) =>
                          AppFormatters.normalizeIndianPhone(v ?? '') == null
                              ? 'Enter valid mobile'
                              : null,
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _upiCtrl,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(
                        labelText: 'UPI ID',
                        hintText: 'e.g. sharmakirana@okaxis',
                        prefixIcon: Icon(Icons.qr_code_2),
                      ),
                      validator: AppFormatters.validateUpiId,
                    ),
                    const SizedBox(height: 14),
                    FilledButton(
                      onPressed: _savingProfile ? null : _saveProfile,
                      child: const Text('Save Shop Profile'),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Card(
            child: SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 6,
              ),
              secondary: const Icon(Icons.fingerprint),
              title: const Text(
                'Biometric / Device PIN App Lock',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: const Text(
                'Require fingerprint or phone PIN when opening ShopKhata',
              ),
              value: profile?.biometricLockEnabled ?? false,
              onChanged: _onToggleLock,
            ),
          ),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Offline JSON Backup & Restore',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Export shop details, customers, and transactions as JSON. Bill photo binaries stay stored on this device.',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _workingBackup ? null : _exportAndShare,
                    icon: const Icon(Icons.ios_share),
                    label: const Text('Export & Share JSON Backup'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _workingBackup ? null : _saveLocalOnly,
                    icon: const Icon(Icons.save_alt),
                    label: const Text('Save Snapshot'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _showPasteRestoreDialog,
                    icon: const Icon(Icons.restore),
                    label: const Text('Paste JSON to Restore'),
                  ),
                  if (_backups.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    const Divider(height: 1),
                    const SizedBox(height: 10),
                    Text(
                      'Local Snapshots (${_backups.length})',
                      style: theme.textTheme.labelLarge,
                    ),
                    const SizedBox(height: 6),
                    for (final file in _backups.take(5))
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        minTileHeight: 52,
                        leading: const Icon(Icons.description_outlined),
                        title: Text(
                          p.basename(file.path),
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          AppFormatters.formatDateTime(file.lastModifiedSync()),
                        ),
                        trailing: TextButton(
                          onPressed: () async {
                            final raw = await file.readAsString();
                            await _confirmAndRestoreJson(raw);
                          },
                          child: const Text('Restore'),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PasteRestoreDialog extends StatefulWidget {
  const _PasteRestoreDialog();

  @override
  State<_PasteRestoreDialog> createState() => _PasteRestoreDialogState();
}

class _PasteRestoreDialogState extends State<_PasteRestoreDialog> {
  final _jsonCtrl = TextEditingController();

  @override
  void dispose() {
    _jsonCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Restore from JSON'),
      content: SizedBox(
        width: double.maxFinite,
        child: TextField(
          controller: _jsonCtrl,
          maxLines: 8,
          decoration: const InputDecoration(
            hintText: 'Paste exported ShopKhata JSON backup here...',
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _jsonCtrl.text.trim()),
          child: const Text('Validate & Restore'),
        ),
      ],
    );
  }
}

class _SupabaseConfigDialog extends StatefulWidget {
  final String initialUrl;
  final String initialAnonKey;

  const _SupabaseConfigDialog({
    required this.initialUrl,
    required this.initialAnonKey,
  });

  @override
  State<_SupabaseConfigDialog> createState() => _SupabaseConfigDialogState();
}

class _SupabaseConfigDialogState extends State<_SupabaseConfigDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _urlCtrl;
  late final TextEditingController _keyCtrl;

  @override
  void initState() {
    super.initState();
    _urlCtrl = TextEditingController(text: widget.initialUrl);
    _keyCtrl = TextEditingController(text: widget.initialAnonKey);
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    _keyCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Configure Supabase'),
      content: SizedBox(
        width: double.maxFinite,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                key: const Key('settings_supabase_url_field'),
                controller: _urlCtrl,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'Supabase URL',
                  hintText: 'https://xyz.supabase.co',
                ),
                validator: (v) {
                  final raw = (v ?? '').trim();
                  final uri = Uri.tryParse(raw);
                  if (raw.isEmpty ||
                      uri == null ||
                      !uri.hasScheme ||
                      uri.host.isEmpty) {
                    return 'Enter a valid Supabase URL';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('settings_supabase_key_field'),
                controller: _keyCtrl,
                decoration: const InputDecoration(
                  labelText: 'Supabase Anon Key',
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty)
                        ? 'Enter Supabase anon key'
                        : null,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('settings_supabase_save_button'),
          onPressed: () {
            if (!_formKey.currentState!.validate()) return;
            Navigator.pop(
              context,
              (url: _urlCtrl.text.trim(), anonKey: _keyCtrl.text.trim()),
            );
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}
