import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/customer.dart';
import '../providers/ledger_provider.dart';
import '../services/supabase_sync_service.dart';
import '../utils/app_theme.dart';
import '../utils/formatters.dart';
import 'auth_screen.dart';
import 'customer_ledger_screen.dart';
import 'settings_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openAddCustomerSheet({Customer? existing}) async {
    final provider = context.read<LedgerProvider>();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => _AddCustomerSheet(
        existing: existing,
        onLoadContacts: provider.loadDeviceContacts,
        onSave: (name, phone, creditLimit) async {
          await provider.addOrUpdateCustomer(
            id: existing?.id,
            name: name,
            phone: phone,
            creditLimit: creditLimit,
          );
        },
      ),
    );
  }

  Future<void> _handleSyncPressed() async {
    final provider = context.read<LedgerProvider>();
    final result = await provider.syncNow();
    if (!mounted) return;
    if (result.outcome == SyncOutcome.offline) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Offline — changes saved locally.')),
      );
    } else if (result.outcome == SyncOutcome.failed) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.errorMessage ?? 'Sync failed. Try again.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<LedgerProvider>();
    final palette = LedgerPalette.of(context);
    final summary = provider.summary;
    final customers = provider.filteredCustomers;
    final shopName = provider.shopProfile?.shopName ?? 'ShopKhata';

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              shopName,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            if (provider.shopProfile != null)
              Text(
                provider.shopProfile!.upiId.trim().isNotEmpty
                    ? 'UPI: ${provider.shopProfile!.upiId}'
                    : provider.shopProfile!.ownerName,
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
        ),
        actions: [
          if (provider.isSignedIn)
            IconButton(
              key: const Key('dashboard_sync_button'),
              tooltip: provider.isSyncing
                  ? 'Syncing...'
                  : !provider.isOnline
                  ? 'Offline — tap to retry sync'
                  : provider.lastSyncError != null
                  ? 'Sync error — tap to retry'
                  : 'Synced — tap to sync now',
              onPressed: provider.isSyncing ? null : _handleSyncPressed,
              icon: provider.isSyncing
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      !provider.isOnline
                          ? Icons.cloud_off_outlined
                          : provider.lastSyncError != null
                          ? Icons.sync_problem_outlined
                          : Icons.cloud_done_outlined,
                      color: !provider.isOnline
                          ? null
                          : provider.lastSyncError != null
                          ? palette.warningAmber
                          : palette.gotGreen,
                    ),
            )
          else
            TextButton.icon(
              key: const Key('dashboard_signin_button'),
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const AuthScreen(),
                  ),
                );
              },
              icon: const Icon(Icons.cloud_upload_outlined, size: 18),
              label: const Text('Sign In'),
            ),
          IconButton(
            key: const Key('settings_button'),
            tooltip: 'Settings & Backup',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const SettingsScreen(),
                ),
              );
            },
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('add_customer_fab'),
        onPressed: () => _openAddCustomerSheet(),
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Add Customer'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _SummaryMetricCard(
                        title: 'Total Receivable',
                        value: AppFormatters.formatInr(summary.totalReceivable),
                        subtitle: 'You will get',
                        backgroundColor: palette.gotContainer,
                        accentColor: palette.gotGreen,
                        textColor: palette.onGotContainer,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _SummaryMetricCard(
                        title: 'Total Payable',
                        value: AppFormatters.formatInr(summary.totalPayable),
                        subtitle: 'You will give',
                        backgroundColor: palette.gaveContainer,
                        accentColor: palette.gaveRed,
                        textColor: palette.onGaveContainer,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => provider.setFilter(
                    provider.activeFilter == CustomerFilter.overdue
                        ? CustomerFilter.all
                        : CustomerFilter.overdue,
                  ),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 52),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: summary.overdueCount > 0
                          ? palette.warningContainer
                          : Theme.of(context).cardTheme.color,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: palette.borderSubtle),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.schedule_outlined,
                          color: summary.overdueCount > 0
                              ? palette.warningAmber
                              : Theme.of(context).colorScheme.primary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Overdue Today',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                              if (summary.dueTodayCount > 0)
                                Text(
                                  '+ ${summary.dueTodayCount} due today',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: summary.overdueCount > 0
                                ? palette.warningAmber
                                : Theme.of(context).colorScheme.secondaryContainer,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            '${summary.overdueCount}',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: summary.overdueCount > 0
                                  ? Colors.white
                                  : Theme.of(
                                      context,
                                    ).colorScheme.onSecondaryContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const Key('dashboard_search_field'),
                  controller: _searchController,
                  onChanged: provider.setSearchQuery,
                  decoration: InputDecoration(
                    hintText: 'Search customer name or phone',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: provider.searchQuery.isNotEmpty
                        ? IconButton(
                            tooltip: 'Clear search',
                            icon: const Icon(Icons.clear),
                            onPressed: () {
                              _searchController.clear();
                              provider.setSearchQuery('');
                            },
                          )
                        : null,
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 48,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      _FilterChipItem(
                        label: 'All',
                        selected: provider.activeFilter == CustomerFilter.all,
                        onSelected: () =>
                            provider.setFilter(CustomerFilter.all),
                      ),
                      const SizedBox(width: 8),
                      _FilterChipItem(
                        label: 'Overdue',
                        selected:
                            provider.activeFilter == CustomerFilter.overdue,
                        onSelected: () =>
                            provider.setFilter(CustomerFilter.overdue),
                      ),
                      const SizedBox(width: 8),
                      _FilterChipItem(
                        label: 'Due Today',
                        selected:
                            provider.activeFilter == CustomerFilter.dueToday,
                        onSelected: () =>
                            provider.setFilter(CustomerFilter.dueToday),
                      ),
                      const SizedBox(width: 8),
                      _FilterChipItem(
                        label: 'Settled',
                        selected:
                            provider.activeFilter == CustomerFilter.settled,
                        onSelected: () =>
                            provider.setFilter(CustomerFilter.settled),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: customers.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.people_outline,
                            size: 52,
                            color: Theme.of(context).colorScheme.outline,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            provider.customers.isEmpty
                                ? 'No customers yet'
                                : 'No matching customers',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            provider.customers.isEmpty
                                ? 'Tap "+ Add Customer" below or import directly from Contacts.'
                                : 'Try clearing your search or switching filter chips.',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 88),
                    itemCount: customers.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final customer = customers[index];
                      return _CustomerRowCard(
                        customer: customer,
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => CustomerLedgerScreen(
                                customerId: customer.id,
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _SummaryMetricCard extends StatelessWidget {
  final String title;
  final String value;
  final String subtitle;
  final Color backgroundColor;
  final Color accentColor;
  final Color textColor;

  const _SummaryMetricCard({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.backgroundColor,
    required this.accentColor,
    required this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: textColor,
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: accentColor,
              ),
            ),
          ),
          Text(
            subtitle,
            style: TextStyle(fontSize: 11, color: textColor),
          ),
        ],
      ),
    );
  }
}

class _FilterChipItem extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onSelected;

  const _FilterChipItem({
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => onSelected(),
      ),
    );
  }
}

class _CustomerRowCard extends StatelessWidget {
  final Customer customer;
  final VoidCallback onTap;

  const _CustomerRowCard({required this.customer, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final palette = LedgerPalette.of(context);
    final theme = Theme.of(context);

    final Color amountColor;
    final String amountText;
    final String balanceHint;

    if (customer.netBalance > 0) {
      amountColor = palette.gotGreen;
      amountText = AppFormatters.formatInr(customer.netBalance);
      balanceHint = "You'll get";
    } else if (customer.netBalance < 0) {
      amountColor = palette.gaveRed;
      amountText = AppFormatters.formatInrAbs(customer.netBalance);
      balanceHint = "You'll give";
    } else {
      amountColor = theme.colorScheme.onSurfaceVariant;
      amountText = AppFormatters.formatInr(0);
      balanceHint = 'Settled';
    }

    final (String? badgeLabel, Color? badgeBg, Color? badgeFg) =
        switch (customer.dueStatus) {
          DueStatus.overdue => (
            'Overdue${customer.nextDueDate != null ? ' • ${AppFormatters.formatDate(customer.nextDueDate!)}' : ''}',
            palette.gaveContainer,
            palette.onGaveContainer,
          ),
          DueStatus.dueToday => (
            'Due Today',
            palette.warningContainer,
            palette.onWarningContainer,
          ),
          DueStatus.open when customer.nextDueDate != null => (
            'Due ${AppFormatters.formatDate(customer.nextDueDate!)}',
            theme.colorScheme.secondaryContainer,
            theme.colorScheme.onSecondaryContainer,
          ),
          _ => (null, null, null),
        };

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: theme.colorScheme.primaryContainer,
                foregroundColor: theme.colorScheme.onPrimaryContainer,
                child: Text(
                  customer.initials,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      customer.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      customer.phone,
                      style: theme.textTheme.bodySmall,
                    ),
                    if (badgeLabel != null) ...[
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: badgeBg,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          badgeLabel,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: badgeFg,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    amountText,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: amountColor,
                    ),
                  ),
                  Text(
                    balanceHint,
                    style: TextStyle(fontSize: 11, color: amountColor),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AddCustomerSheet extends StatefulWidget {
  final Customer? existing;
  final Future<List<DeviceContactOption>> Function() onLoadContacts;
  final Future<void> Function(String name, String phone, int? creditLimit)
  onSave;

  const _AddCustomerSheet({
    this.existing,
    required this.onLoadContacts,
    required this.onSave,
  });

  @override
  State<_AddCustomerSheet> createState() => _AddCustomerSheetState();
}

class _AddCustomerSheetState extends State<_AddCustomerSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _limitCtrl;
  bool _saving = false;
  bool _loadingContacts = false;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.existing?.name ?? '');
    _phoneCtrl = TextEditingController(text: widget.existing?.phone ?? '');
    _limitCtrl = TextEditingController(
      text: widget.existing?.creditLimit?.toString() ?? '',
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _limitCtrl.dispose();
    super.dispose();
  }

  Future<void> _importContact() async {
    setState(() => _loadingContacts = true);
    try {
      final contacts = await widget.onLoadContacts();
      if (!mounted) return;
      if (contacts.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No contacts with phone numbers found.')),
        );
        return;
      }

      final picked = await showModalBottomSheet<DeviceContactOption>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (ctx) => _ContactsPickerModal(contacts: contacts),
      );
      if (picked != null && mounted) {
        setState(() {
          _nameCtrl.text = picked.name;
          _phoneCtrl.text = picked.phone;
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Contacts import failed: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _loadingContacts = false);
      }
    }
  }

  Future<void> _submit() async {
    if (_saving) return;
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final limit = int.tryParse(_limitCtrl.text.trim());
      await widget.onSave(
        _nameCtrl.text.trim(),
        _phoneCtrl.text.trim(),
        limit,
      );
      if (mounted) {
        Navigator.of(context).pop();
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.existing != null;
    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 16,
        bottom: MediaQuery.viewInsetsOf(context).bottom + 16,
      ),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      isEditing ? 'Edit Customer' : 'Add Customer',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              if (!isEditing) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _loadingContacts ? null : _importContact,
                  icon: _loadingContacts
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.contacts_outlined),
                  label: const Text('Import from Phone Contacts'),
                ),
              ],
              const SizedBox(height: 12),
              TextFormField(
                controller: _nameCtrl,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Customer Name *',
                  prefixIcon: Icon(Icons.person_outline),
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty)
                        ? 'Enter customer name'
                        : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _phoneCtrl,
                keyboardType: TextInputType.phone,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9+\- ]')),
                ],
                decoration: const InputDecoration(
                  labelText: 'Mobile Number *',
                  hintText: 'e.g. 9876543210',
                  prefixIcon: Icon(Icons.phone_outlined),
                ),
                validator: (v) =>
                    AppFormatters.normalizeIndianPhone(v ?? '') == null
                        ? 'Enter valid 10-digit mobile number'
                        : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _limitCtrl,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  prefixText: '₹ ',
                  labelText: 'Credit Limit (Optional)',
                  hintText: 'e.g. 5000',
                  prefixIcon: Icon(Icons.shield_outlined),
                ),
              ),
              const SizedBox(height: 18),
              FilledButton(
                onPressed: _saving ? null : _submit,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                child: Text(isEditing ? 'Update Customer' : 'Save Customer'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ContactsPickerModal extends StatefulWidget {
  final List<DeviceContactOption> contacts;

  const _ContactsPickerModal({required this.contacts});

  @override
  State<_ContactsPickerModal> createState() => _ContactsPickerModalState();
}

class _ContactsPickerModalState extends State<_ContactsPickerModal> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final filtered = widget.contacts.where((c) {
      if (q.isEmpty) return true;
      return c.name.toLowerCase().contains(q) ||
          c.phone.toLowerCase().contains(q);
    }).toList();

    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.78,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Select Contact',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              autofocus: true,
              onChanged: (v) => setState(() => _query = v),
              decoration: const InputDecoration(
                hintText: 'Search contacts...',
                prefixIcon: Icon(Icons.search),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ListView.builder(
              itemCount: filtered.length,
              itemBuilder: (context, index) {
                final contact = filtered[index];
                return ListTile(
                  minTileHeight: 56,
                  leading: CircleAvatar(
                    child: Text(
                      contact.name.isEmpty
                          ? '?'
                          : contact.name[0].toUpperCase(),
                    ),
                  ),
                  title: Text(contact.name),
                  subtitle: Text(contact.phone),
                  onTap: () => Navigator.of(context).pop(contact),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
