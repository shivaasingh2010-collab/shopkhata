import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../models/customer.dart';
import '../models/shop_profile.dart';
import '../services/whatsapp_upi_service.dart';
import '../utils/app_theme.dart';
import '../utils/formatters.dart';

class UpiQrSheet extends StatefulWidget {
  final ShopProfile shop;
  final Customer customer;

  const UpiQrSheet({
    super.key,
    required this.shop,
    required this.customer,
  });

  @override
  State<UpiQrSheet> createState() => _UpiQrSheetState();
}

class _UpiQrSheetState extends State<UpiQrSheet> {
  late final TextEditingController _amountController;

  @override
  void initState() {
    super.initState();
    final initialAmount = widget.customer.netBalance > 0
        ? widget.customer.netBalance.toString()
        : '';
    _amountController = TextEditingController(text: initialAmount);
    _amountController.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  int? get _amountInr {
    final parsed = int.tryParse(_amountController.text.trim());
    if (parsed == null || parsed <= 0) return null;
    return parsed;
  }

  @override
  Widget build(BuildContext context) {
    final palette = LedgerPalette.of(context);
    final upiId = widget.shop.upiId.trim();

    if (upiId.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.qr_code_2, size: 28),
                const SizedBox(width: 10),
                Text(
                  'UPI QR Not Configured',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Text(
              'Add your shop UPI ID (e.g. yourshop@okaxis) in Settings to show instant payment QR codes at the counter.',
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () {
                if (Navigator.of(context).canPop()) {
                  Navigator.of(context).pop();
                }
              },
              child: const Text('Close'),
            ),
          ],
        ),
      );
    }

    final amount = _amountInr;
    final upiUri = WhatsappUpiService.buildUpiUri(
      upiId: upiId,
      payeeName: widget.shop.shopName,
      amountInr: amount,
      transactionNote: 'Khata payment - ${widget.customer.name}',
    );

    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 16,
        bottom: MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Scan & Pay via UPI',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${widget.shop.shopName} • $upiId',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () {
                    if (Navigator.of(context).canPop()) {
                      Navigator.of(context).pop();
                    }
                  },
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Center(
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: palette.borderSubtle),
                ),
                child: Column(
                  children: [
                    QrImageView(
                      data: upiUri,
                      version: QrVersions.auto,
                      size: 210,
                      backgroundColor: Colors.white,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      amount != null
                          ? AppFormatters.formatInr(amount)
                          : 'Open Amount',
                      style: const TextStyle(
                        color: Colors.black87,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const Key('upi_amount_field'),
              controller: _amountController,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                prefixText: '₹ ',
                labelText: 'Payment Amount (leave blank for open QR)',
                prefixIcon: Icon(Icons.currency_rupee),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: upiUri));
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('UPI payment link copied'),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.copy_outlined),
                    label: const Text('Copy Link'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () async {
                      final launched =
                          await WhatsappUpiService.launchUpiPayment(upiUri);
                      if (!launched && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'No UPI payment app found on this device.',
                            ),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.open_in_new),
                    label: const Text('Open UPI App'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
