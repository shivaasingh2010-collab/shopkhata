import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/customer.dart';
import '../models/ledger_transaction.dart';
import '../providers/ledger_provider.dart';
import '../services/database_service.dart';
import '../services/pdf_statement_service.dart';
import '../services/whatsapp_upi_service.dart';
import '../utils/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/add_transaction_sheet.dart';
import '../widgets/upi_qr_sheet.dart';

class CustomerLedgerScreen extends StatefulWidget {
  final String customerId;

  const CustomerLedgerScreen({super.key, required this.customerId});

  @override
  State<CustomerLedgerScreen> createState() => _CustomerLedgerScreenState();
}

class _CustomerLedgerScreenState extends State<CustomerLedgerScreen> {
  final _pdfService = const PdfStatementService();
  final _scrollController = ScrollController();

  List<LedgerTransactionWithRunningBalance> _entries = const [];
  bool _loadingEntries = true;
  bool _exportingPdf = false;

  @override
  void initState() {
    super.initState();
    _loadEntries();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadEntries({bool scrollToBottom = false}) async {
    final entries = await context.read<LedgerProvider>().getCustomerLedger(
      widget.customerId,
    );
    if (!mounted) return;
    setState(() {
      _entries = entries;
      _loadingEntries = false;
    });
    if (scrollToBottom && entries.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
        }
      });
    }
  }

  Future<void> _openTransactionSheet(
    Customer customer,
    TransactionType initialType,
  ) async {
    final provider = context.read<LedgerProvider>();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => AddTransactionSheet(
        customer: customer,
        initialType: initialType,
        onCheckCreditLimit: (amount) =>
            provider.previewCreditLimit(customer, amount),
        onPersistPhoto: provider.persistBillPhoto,
        onSubmit: (tx) async {
          await provider.addTransaction(tx);
          await _loadEntries(scrollToBottom: true);
        },
      ),
    );
  }

  Future<void> _openUpiQrSheet(Customer customer) async {
    final shop = context.read<LedgerProvider>().shopProfile;
    if (shop == null) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => UpiQrSheet(shop: shop, customer: customer),
    );
  }

  Future<void> _sharePdf(Customer customer) async {
    final provider = context.read<LedgerProvider>();
    final shop = provider.shopProfile;
    if (shop == null || _exportingPdf) return;
    setState(() => _exportingPdf = true);
    try {
      final latestEntries = await provider.getCustomerLedger(customer.id);
      if (mounted) {
        setState(() {
          _entries = latestEntries;
          _loadingEntries = false;
        });
      }
      await _pdfService.shareCustomerStatement(
        shop: shop,
        customer: customer,
        entries: latestEntries,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not share PDF: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _exportingPdf = false);
      }
    }
  }

  Future<void> _printPdf(Customer customer) async {
    final provider = context.read<LedgerProvider>();
    final shop = provider.shopProfile;
    if (shop == null) return;
    try {
      final latestEntries = await provider.getCustomerLedger(customer.id);
      if (mounted) {
        setState(() {
          _entries = latestEntries;
          _loadingEntries = false;
        });
      }
      await _pdfService.printCustomerStatement(
        shop: shop,
        customer: customer,
        entries: latestEntries,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Print unavailable: $e')),
        );
      }
    }
  }

  Future<void> _confirmDeleteTransaction(LedgerTransaction tx) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Transaction?'),
        content: Text(
          'Remove ${tx.type.label} ${AppFormatters.formatInr(tx.amount)} from this ledger? Running balances will recalculate automatically.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await context.read<LedgerProvider>().deleteTransaction(tx.id);
      await _loadEntries();
    }
  }

  Future<void> _editCreditLimit(Customer customer) async {
    final result = await showDialog<({String name, String phone, int? limit})>(
      context: context,
      builder: (_) => _EditCustomerDialog(customer: customer),
    );

    if (result != null && mounted) {
      await context.read<LedgerProvider>().addOrUpdateCustomer(
        id: customer.id,
        name: result.name,
        phone: result.phone,
        creditLimit: result.limit,
      );
      await _loadEntries();
    }
  }

  Future<void> _confirmDeleteCustomer(Customer customer) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Customer?'),
        content: Text(
          'Permanently delete ${customer.name} and all ${_entries.length} ledger entries?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await context.read<LedgerProvider>().deleteCustomer(customer.id);
      if (mounted) {
        Navigator.of(context).pop();
      }
    }
  }

  void _showPhotoPreview(String photoPath) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppBar(
              title: const Text('Bill Photo'),
              automaticallyImplyLeading: false,
              actions: [
                IconButton(
                  onPressed: () => Navigator.pop(ctx),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 420),
              child: Image.file(
                File(photoPath),
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('Image file not found on device.'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<LedgerProvider>();
    final customer = provider.findCustomerInMemory(widget.customerId);
    final shop = provider.shopProfile;
    final palette = LedgerPalette.of(context);

    if (customer == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Customer Ledger')),
        body: const Center(child: Text('Customer not found.')),
      );
    }

    final Color balanceColor;
    final String balanceHeadline;
    if (customer.netBalance > 0) {
      balanceColor = palette.gotGreen;
      balanceHeadline =
          'You will get ${AppFormatters.formatInr(customer.netBalance)}';
    } else if (customer.netBalance < 0) {
      balanceColor = palette.gaveRed;
      balanceHeadline =
          'You will give ${AppFormatters.formatInrAbs(customer.netBalance)}';
    } else {
      balanceColor = Theme.of(context).colorScheme.onSurfaceVariant;
      balanceHeadline = 'Account Settled (${AppFormatters.formatInr(0)})';
    }

    final creditLimit = customer.creditLimit;
    final showCreditBar = creditLimit != null && creditLimit > 0;
    final creditRatio = showCreditBar
        ? (customer.netBalance > 0 ? customer.netBalance / creditLimit : 0.0)
              .clamp(0.0, 1.0)
        : 0.0;
    final Color creditBarColor;
    if (!showCreditBar) {
      creditBarColor = palette.gotGreen;
    } else if (customer.netBalance > creditLimit) {
      creditBarColor = palette.gaveRed;
    } else if (customer.netBalance >= (creditLimit * 0.75).ceil()) {
      creditBarColor = palette.warningAmber;
    } else {
      creditBarColor = palette.gotGreen;
    }

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              customer.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            Text(
              customer.phone,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Call Customer',
            icon: const Icon(Icons.call_outlined),
            onPressed: () async {
              final ok = await WhatsappUpiService.launchPhoneCall(
                customer.phone,
              );
              if (!ok && context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Could not open dialer.')),
                );
              }
            },
          ),
          IconButton(
            tooltip: 'Share PDF Statement',
            icon: _exportingPdf
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.picture_as_pdf_outlined),
            onPressed: (_exportingPdf || _loadingEntries)
                ? null
                : () => _sharePdf(customer),
          ),
          PopupMenuButton<String>(
            onSelected: (action) {
              if (action == 'print') _printPdf(customer);
              if (action == 'edit') _editCreditLimit(customer);
              if (action == 'delete') _confirmDeleteCustomer(customer);
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'print', child: Text('Print PDF Statement')),
              PopupMenuItem(value: 'edit', child: Text('Edit Customer / Limit')),
              PopupMenuItem(value: 'delete', child: Text('Delete Customer')),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            decoration: BoxDecoration(
              color: Theme.of(context).cardTheme.color,
              border: Border(
                bottom: BorderSide(color: palette.borderSubtle),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Text(
                      balanceHeadline,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: balanceColor,
                      ),
                    ),
                    if (customer.nextDueDate != null && customer.netBalance > 0)
                      Text(
                        'Due: ${AppFormatters.formatDate(customer.nextDueDate!)}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: customer.dueStatus == DueStatus.overdue
                              ? palette.gaveRed
                              : palette.warningAmber,
                        ),
                      ),
                  ],
                ),
                if (showCreditBar) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 2,
                    children: [
                      Text(
                        'Credit Limit: ${AppFormatters.formatInr(customer.netBalance > 0 ? customer.netBalance : 0)} / ${AppFormatters.formatInr(creditLimit)}',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (customer.netBalance > creditLimit)
                        Text(
                          'Limit Exceeded',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: palette.gaveRed,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: creditRatio,
                      minHeight: 8,
                      color: creditBarColor,
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: shop == null
                            ? null
                            : () async {
                                final ok =
                                    await WhatsappUpiService.launchWhatsAppReminder(
                                      shop: shop,
                                      customer: customer,
                                    );
                                if (!ok && context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Could not launch WhatsApp for this number.',
                                      ),
                                    ),
                                  );
                                }
                              },
                        icon: const Icon(Icons.chat_outlined),
                        label: const Text(
                          'WhatsApp',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _openUpiQrSheet(customer),
                        icon: const Icon(Icons.qr_code_2),
                        label: const Text(
                          'UPI QR',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: _loadingEntries
                ? const Center(child: CircularProgressIndicator())
                : _entries.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'No entries yet for ${customer.name}.\nTap YOU GAVE ₹ or YOU GOT ₹ below to record a transaction.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                  )
                : ListView.separated(
                    controller: _scrollController,
                    padding: const EdgeInsets.all(16),
                    itemCount: _entries.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final entry = _entries[index];
                      final tx = entry.transaction;
                      final isGave = tx.type == TransactionType.gave;
                      final bubbleBg = isGave
                          ? palette.gaveContainer
                          : palette.gotContainer;
                      final amountColor = isGave
                          ? palette.gaveRed
                          : palette.gotGreen;
                      final textColor = isGave
                          ? palette.onGaveContainer
                          : palette.onGotContainer;

                      return Align(
                        alignment: isGave
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: MediaQuery.sizeOf(context).width * 0.82,
                          ),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onLongPress: () => _confirmDeleteTransaction(tx),
                            child: Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: bubbleBg,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: palette.borderSubtle),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        AppFormatters.formatInr(tx.amount),
                                        style: TextStyle(
                                          fontSize: 19,
                                          fontWeight: FontWeight.w800,
                                          color: amountColor,
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Theme.of(
                                            context,
                                          ).colorScheme.surface,
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                        ),
                                        child: Text(
                                          '${tx.type.label} • ${tx.paymentMode.label}',
                                          style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (tx.description.trim().isNotEmpty) ...[
                                    const SizedBox(height: 6),
                                    Text(
                                      tx.description.trim(),
                                      style: TextStyle(
                                        fontWeight: FontWeight.w500,
                                        color: textColor,
                                      ),
                                    ),
                                  ],
                                  if (tx.billPhotoPath != null) ...[
                                    const SizedBox(height: 8),
                                    GestureDetector(
                                      onTap: () =>
                                          _showPhotoPreview(tx.billPhotoPath!),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(8),
                                        child: Image.file(
                                          File(tx.billPhotoPath!),
                                          height: 90,
                                          width: 140,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, _, _) => Container(
                                            padding: const EdgeInsets.all(8),
                                            color: Colors.black12,
                                            child: const Text('Bill attached'),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 8),
                                  SizedBox(
                                    width: double.infinity,
                                    child: Wrap(
                                      alignment: WrapAlignment.spaceBetween,
                                      spacing: 10,
                                      runSpacing: 4,
                                      children: [
                                        Text(
                                          '${AppFormatters.formatDate(tx.createdAt)}${tx.dueDate != null ? ' • Due ${AppFormatters.formatDate(tx.dueDate!)}' : ''}',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: textColor.withValues(
                                              alpha: 0.85,
                                            ),
                                          ),
                                        ),
                                        Text(
                                          _runningBalText(entry.runningBalance),
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: textColor,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              decoration: BoxDecoration(
                color: Theme.of(context).cardTheme.color,
                border: Border(top: BorderSide(color: palette.borderSubtle)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      key: const Key('ledger_gave_btn'),
                      onPressed: () =>
                          _openTransactionSheet(customer, TransactionType.gave),
                      style: FilledButton.styleFrom(
                        backgroundColor: palette.gaveRed,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(54),
                      ),
                      child: const Text('YOU GAVE ₹'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      key: const Key('ledger_got_btn'),
                      onPressed: () =>
                          _openTransactionSheet(customer, TransactionType.got),
                      style: FilledButton.styleFrom(
                        backgroundColor: palette.gotGreen,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(54),
                      ),
                      child: const Text('YOU GOT ₹'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _runningBalText(int balance) {
    if (balance > 0) return 'Bal: ${AppFormatters.formatInr(balance)}';
    if (balance < 0) return 'Bal: ${AppFormatters.formatInrAbs(balance)} Cr';
    return 'Bal: ${AppFormatters.formatInr(0)}';
  }
}

class _EditCustomerDialog extends StatefulWidget {
  final Customer customer;

  const _EditCustomerDialog({required this.customer});

  @override
  State<_EditCustomerDialog> createState() => _EditCustomerDialogState();
}

class _EditCustomerDialogState extends State<_EditCustomerDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _limitCtrl;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.customer.name);
    _phoneCtrl = TextEditingController(text: widget.customer.phone);
    _limitCtrl = TextEditingController(
      text: widget.customer.creditLimit?.toString() ?? '',
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _limitCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Edit Customer'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _nameCtrl,
                decoration: const InputDecoration(labelText: 'Name *'),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Required' : null,
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Mobile *'),
                validator: (v) =>
                    AppFormatters.normalizeIndianPhone(v ?? '') == null
                        ? 'Valid 10-digit mobile required'
                        : null,
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _limitCtrl,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  prefixText: '₹ ',
                  labelText: 'Credit Limit (Optional)',
                ),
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
          onPressed: () {
            if (_formKey.currentState!.validate()) {
              Navigator.pop(context, (
                name: _nameCtrl.text.trim(),
                phone: _phoneCtrl.text.trim(),
                limit: int.tryParse(_limitCtrl.text.trim()),
              ));
            }
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}
