import 'package:intl/intl.dart';

class AppFormatters {
  AppFormatters._();

  static final NumberFormat _inrFormat = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );

  static final DateFormat _displayDateFormat = DateFormat('dd/MM/yyyy');
  static final DateFormat _dateTimeFormat = DateFormat('dd/MM/yyyy, hh:mm a');
  static final DateFormat _keyDateFormat = DateFormat('yyyy-MM-dd');
  static final RegExp _indianMobileBody = RegExp(r'^[6-9]\d{9}$');
  static final RegExp _upiRegex = RegExp(
    r'^[a-zA-Z0-9._-]+@[a-zA-Z0-9.-]{2,}$',
  );

  static int _idCounter = 0;

  static String formatInr(int amount) => _inrFormat.format(amount);

  static String formatInrAbs(int amount) => _inrFormat.format(amount.abs());

  static String formatDate(DateTime date) =>
      _displayDateFormat.format(date.toLocal());

  static String formatDateTime(DateTime date) =>
      _dateTimeFormat.format(date.toLocal());

  static String dateKey(DateTime date) =>
      _keyDateFormat.format(DateTime(date.year, date.month, date.day));

  static DateTime? parseDateKey(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final parsed = DateTime.tryParse(raw.trim());
    if (parsed == null) return null;
    return DateTime(parsed.year, parsed.month, parsed.day);
  }

  /// Normalizes Indian mobile numbers into `91XXXXXXXXXX` (`[6-9]` start, 10 digits)
  /// or returns E.164 digits when an explicit non-Indian `+` country code is given.
  /// Rejects typos like 11-digit numbers or `0000000000` by returning `null`.
  static String? normalizeIndianPhone(String raw) {
    final trimmed = raw.trim();
    final hasExplicitPlus = trimmed.startsWith('+');
    final digits = trimmed.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 10 || digits.length > 15) {
      return null;
    }
    if (digits.length == 10) {
      return _indianMobileBody.hasMatch(digits) ? '91$digits' : null;
    }
    if (digits.length == 11 && digits.startsWith('0')) {
      final body = digits.substring(1);
      return _indianMobileBody.hasMatch(body) ? '91$body' : null;
    }
    if (digits.length == 12 && digits.startsWith('91')) {
      final body = digits.substring(2);
      return _indianMobileBody.hasMatch(body) ? digits : null;
    }
    if (digits.length == 14 && digits.startsWith('0091')) {
      final body = digits.substring(4);
      return _indianMobileBody.hasMatch(body) ? '91$body' : null;
    }
    if (hasExplicitPlus && !digits.startsWith('91')) {
      return digits;
    }
    return null;
  }

  static String? validateUpiId(String? raw) {
    final trimmed = (raw ?? '').trim();
    if (trimmed.isEmpty) return null;
    if (!_upiRegex.hasMatch(trimmed)) {
      return 'Enter valid UPI ID (e.g. shop@okaxis)';
    }
    return null;
  }

  static String generateId(String prefix) {
    _idCounter = (_idCounter + 1) % 1000000;
    final micros = DateTime.now().microsecondsSinceEpoch;
    return '${prefix}_${micros}_$_idCounter';
  }
}
