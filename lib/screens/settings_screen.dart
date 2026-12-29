import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import '../providers/ledger_provider.dart';
import '../utils/formatters.dart';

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

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<LedgerProvider>();
    final profile = provider.shopProfile;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Settings & Backup')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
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
