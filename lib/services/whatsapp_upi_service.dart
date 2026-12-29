import 'package:url_launcher/url_launcher.dart';

import '../models/customer.dart';
import '../models/shop_profile.dart';
import '../utils/formatters.dart';

class WhatsappUpiService {
  WhatsappUpiService._();

  static String buildUpiUri({
    required String upiId,
    required String payeeName,
    int? amountInr,
    String? transactionNote,
  }) {
    final params = <String>[
      'pa=${Uri.encodeComponent(upiId.trim())}',
      'pn=${Uri.encodeComponent(payeeName.trim())}',
      if (amountInr != null && amountInr > 0) 'am=$amountInr',
      'cu=INR',
      if (transactionNote != null && transactionNote.trim().isNotEmpty)
        'tn=${Uri.encodeComponent(transactionNote.trim())}',
    ];
    return 'upi://pay?${params.join('&')}';
  }

  static String buildBilingualReminderMessage({
    required ShopProfile shop,
    required Customer customer,
  }) {
    final amountDue = customer.netBalance > 0 ? customer.netBalance : 0;
    final formattedAmount = AppFormatters.formatInr(amountDue);
    final dueLineEn = customer.nextDueDate != null
        ? ' Due date: ${AppFormatters.formatDate(customer.nextDueDate!)}.'
        : '';
    final dueLineHi = customer.nextDueDate != null
        ? ' देय तिथि: ${AppFormatters.formatDate(customer.nextDueDate!)}।'
        : '';

    final upiTrimmed = shop.upiId.trim();
    final upiSection = upiTrimmed.isNotEmpty
        ? '\n\nPay via UPI ID: $upiTrimmed\n${buildUpiUri(upiId: upiTrimmed, payeeName: shop.shopName, amountInr: amountDue > 0 ? amountDue : null, transactionNote: 'Udhar - ${shop.shopName}')}'
        : '';

    if (customer.netBalance > 0) {
      return 'Namaste ${customer.name},\n'
          'Your pending balance at ${shop.shopName} is $formattedAmount.$dueLineEn\n\n'
          'नमस्ते ${customer.name} जी,\n'
          '${shop.shopName} पर आपकी बकाया राशि $formattedAmount है।$dueLineHi '
          'कृपया शीघ्र भुगतान करें।$upiSection\n\n'
          '- ${shop.ownerName} (${shop.shopName})';
    }

    final balanceLabel = customer.netBalance < 0
        ? 'Advance balance of ${AppFormatters.formatInrAbs(customer.netBalance)}'
        : 'Account settled (₹0)';
    return 'Namaste ${customer.name},\n'
        'Ledger update from ${shop.shopName}: $balanceLabel.\n\n'
        'नमस्ते ${customer.name} जी,\n'
        '${shop.shopName} से आपके खाते की जानकारी: $balanceLabel।\n\n'
        '- ${shop.ownerName} (${shop.shopName})';
  }

  static Uri? buildWhatsAppUri({
    required String phone,
    required String message,
  }) {
    final normalized = AppFormatters.normalizeIndianPhone(phone);
    if (normalized == null) return null;
    return Uri.parse(
      'https://wa.me/$normalized?text=${Uri.encodeComponent(message)}',
    );
  }

  static Uri? buildTelUri(String phone) {
    final normalized = AppFormatters.normalizeIndianPhone(phone);
    if (normalized != null) {
      return Uri.parse('tel:+$normalized');
    }
    final cleaned = phone.replaceAll(RegExp(r'[^0-9+]'), '');
    if (cleaned.isEmpty) return null;
    return Uri.parse('tel:$cleaned');
  }

  static Future<bool> launchWhatsAppReminder({
    required ShopProfile shop,
    required Customer customer,
  }) async {
    final message = buildBilingualReminderMessage(
      shop: shop,
      customer: customer,
    );
    final uri = buildWhatsAppUri(phone: customer.phone, message: message);
    if (uri == null) return false;
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  static Future<bool> launchPhoneCall(String phone) async {
    final uri = buildTelUri(phone);
    if (uri == null) return false;
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  static Future<bool> launchUpiPayment(String upiUrl) async {
    final uri = Uri.tryParse(upiUrl);
    if (uri == null) return false;
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
