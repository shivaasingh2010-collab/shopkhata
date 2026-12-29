import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../models/customer.dart';
import '../models/ledger_transaction.dart';
import '../services/database_service.dart';
import '../utils/app_theme.dart';
import '../utils/formatters.dart';

class AddTransactionSheet extends StatefulWidget {
  final Customer customer;
  final TransactionType initialType;
  final Future<void> Function(LedgerTransaction tx) onSubmit;
  final CreditLimitCheckResult Function(int amount) onCheckCreditLimit;
  final Future<String> Function(String sourcePath)? onPersistPhoto;

  const AddTransactionSheet({
    super.key,
    required this.customer,
    required this.initialType,
    required this.onSubmit,
    required this.onCheckCreditLimit,
    this.onPersistPhoto,
  });

  @override
  State<AddTransactionSheet> createState() => _AddTransactionSheetState();
}

class _AddTransactionSheetState extends State<AddTransactionSheet> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _imagePicker = ImagePicker();

  late TransactionType _type;
  PaymentMode _paymentMode = PaymentMode.cash;
  DateTime? _dueDate;
  String? _billPhotoPath;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _type = widget.initialType;
    _amountController.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _amountController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  int get _enteredAmount => int.tryParse(_amountController.text.trim()) ?? 0;

  Future<void> _pickDueDate() async {
    final now = DateTime.now();
    final initial = _dueDate ?? now.add(const Duration(days: 7));
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: now.subtract(const Duration(days: 365)),
      lastDate: now.add(const Duration(days: 365 * 3)),
    );
    if (picked != null && mounted) {
      setState(() {
        _dueDate = DateTime(picked.year, picked.month, picked.day);
      });
    }
  }

  Future<void> _pickBillPhoto(ImageSource source) async {
    try {
      final picked = await _imagePicker.pickImage(
        source: source,
        imageQuality: 80,
        maxWidth: 1600,
      );
      if (picked == null) return;
      if (mounted) {
        setState(() {
          _billPhotoPath = picked.path;
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not attach bill photo: $e')),
        );
      }
    }
  }

  Future<void> _showPhotoSourceSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                minTileHeight: 52,
                leading: const Icon(Icons.camera_alt_outlined),
                title: const Text('Take Bill Photo (Camera)'),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickBillPhoto(ImageSource.camera);
                },
              ),
              ListTile(
                minTileHeight: 52,
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('Choose from Gallery'),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickBillPhoto(ImageSource.gallery);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _submit() async {
    if (_isSaving) return;
    if (!_formKey.currentState!.validate()) return;

    final amount = _enteredAmount;
    if (amount <= 0) return;

    setState(() => _isSaving = true);
    try {
      final persistedPhoto = (_billPhotoPath != null &&
              widget.onPersistPhoto != null)
          ? await widget.onPersistPhoto!(_billPhotoPath!)
          : _billPhotoPath;
      final now = DateTime.now().toUtc();
      final tx = LedgerTransaction(
        id: AppFormatters.generateId('tx'),
        customerId: widget.customer.id,
        type: _type,
        amount: amount,
        description: _descriptionController.text.trim(),
        paymentMode: _paymentMode,
        dueDate: _dueDate,
        billPhotoPath: persistedPhoto,
        createdAt: now,
        updatedAt: now,
      );
      await widget.onSubmit(tx);
      if (mounted && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to save transaction: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = LedgerPalette.of(context);
    final isGave = _type == TransactionType.gave;
    final accentColor = isGave ? palette.gaveRed : palette.gotGreen;
    final limitCheck = isGave && _enteredAmount > 0
        ? widget.onCheckCreditLimit(_enteredAmount)
        : null;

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
                      '${isGave ? "You Gave Credit" : "You Got Payment"} • ${widget.customer.name}',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: 'Close',
                    onPressed: () {
                      if (Navigator.of(context).canPop()) {
                        Navigator.of(context).pop();
                      }
                    },
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SegmentedButton<TransactionType>(
                segments: const [
                  ButtonSegment(
                    value: TransactionType.gave,
                    label: Text('YOU GAVE ₹'),
                    icon: Icon(Icons.arrow_upward),
                  ),
                  ButtonSegment(
                    value: TransactionType.got,
                    label: Text('YOU GOT ₹'),
                    icon: Icon(Icons.arrow_downward),
                  ),
                ],
                selected: {_type},
                onSelectionChanged: (selection) {
                  setState(() => _type = selection.first);
                },
              ),
              const SizedBox(height: 14),
              TextFormField(
                key: const Key('tx_amount_field'),
                controller: _amountController,
                autofocus: true,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                  color: accentColor,
                ),
                decoration: InputDecoration(
                  prefixText: '₹ ',
                  prefixStyle: TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                    color: accentColor,
                  ),
                  labelText: 'Amount (₹)',
                  hintText: '0',
                ),
                validator: (val) {
                  final parsed = int.tryParse((val ?? '').trim());
                  if (parsed == null || parsed <= 0) {
                    return 'Enter an amount greater than ₹0';
                  }
                  return null;
                },
              ),
              if (limitCheck != null &&
                  (limitCheck.level == CreditLimitLevel.approaching ||
                      limitCheck.level == CreditLimitLevel.exceeded)) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: limitCheck.level == CreditLimitLevel.exceeded
                        ? palette.gaveContainer
                        : palette.warningContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        color: limitCheck.level == CreditLimitLevel.exceeded
                            ? palette.onGaveContainer
                            : palette.onWarningContainer,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          limitCheck.level == CreditLimitLevel.exceeded
                              ? 'Credit limit exceeded by ${AppFormatters.formatInr(limitCheck.excessAmount)} (Projected ${AppFormatters.formatInr(limitCheck.projectedBalance)} / ${AppFormatters.formatInr(limitCheck.creditLimit!)})'
                              : 'Approaching credit limit: ${AppFormatters.formatInr(limitCheck.projectedBalance)} of ${AppFormatters.formatInr(limitCheck.creditLimit!)}',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: limitCheck.level == CreditLimitLevel.exceeded
                                ? palette.onGaveContainer
                                : palette.onWarningContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('tx_description_field'),
                controller: _descriptionController,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Bill / Item Description (Optional)',
                  hintText: 'e.g. Rice 25kg, Sugar 5kg, Bill #104',
                  prefixIcon: Icon(Icons.receipt_long_outlined),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Payment Mode',
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: PaymentMode.values.map((mode) {
                  final selected = _paymentMode == mode;
                  return SizedBox(
                    height: 48,
                    child: ChoiceChip(
                      label: Text(mode.label),
                      selected: selected,
                      onSelected: (_) => setState(() => _paymentMode = mode),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _pickDueDate,
                      icon: const Icon(Icons.event_outlined),
                      label: Text(
                        _dueDate == null
                            ? (isGave ? 'Set Due Date' : 'Due Date (Optional)')
                            : 'Due: ${AppFormatters.formatDate(_dueDate!)}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  if (_dueDate != null) ...[
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: 'Clear due date',
                      onPressed: () => setState(() => _dueDate = null),
                      icon: const Icon(Icons.clear),
                    ),
                  ],
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _showPhotoSourceSheet,
                      icon: const Icon(Icons.add_a_photo_outlined),
                      label: Text(
                        _billPhotoPath == null ? 'Attach Bill' : 'Change Photo',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ),
              if (_billPhotoPath != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    border: Border.all(color: palette.borderSubtle),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: Image.file(
                          File(_billPhotoPath!),
                          width: 52,
                          height: 52,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => const SizedBox(
                            width: 52,
                            height: 52,
                            child: Icon(Icons.broken_image_outlined),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Bill photo attached',
                          style: TextStyle(fontWeight: FontWeight.w500),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Remove photo',
                        onPressed: () => setState(() => _billPhotoPath = null),
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              FilledButton(
                key: const Key('tx_submit_button'),
                onPressed: _isSaving ? null : _submit,
                style: FilledButton.styleFrom(
                  backgroundColor: accentColor,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(54),
                ),
                child: _isSaving
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: Colors.white,
                        ),
                      )
                    : Text(
                        isGave
                            ? 'SAVE YOU GAVE ${_enteredAmount > 0 ? AppFormatters.formatInr(_enteredAmount) : "₹"}'
                            : 'SAVE YOU GOT ${_enteredAmount > 0 ? AppFormatters.formatInr(_enteredAmount) : "₹"}',
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
