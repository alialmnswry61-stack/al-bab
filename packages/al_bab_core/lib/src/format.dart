import 'package:intl/intl.dart';

final _iqd = NumberFormat.decimalPattern('en');

/// 10000 -> "10,000 د.ع"
String formatIqd(num amount) => '${_iqd.format(amount)} د.ع';

/// A number with thousands separators, without the currency.
String formatNumber(num n) => _iqd.format(n);

String formatDateTime(DateTime? dt) =>
    dt == null ? '' : DateFormat('yyyy/MM/dd  HH:mm').format(dt.toLocal());

String formatHours(int seconds) {
  final h = seconds ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  return '$h س $m د';
}

/// Normalizes an Iraqi mobile number to E.164 (+9647XXXXXXXXX).
String? normalizeIraqiPhone(String input) {
  var digits = input;
  // Arabic-Indic digits -> Latin.
  const arabic = '٠١٢٣٤٥٦٧٨٩';
  for (var i = 0; i < 10; i++) {
    digits = digits.replaceAll(arabic[i], '$i');
  }
  digits = digits.replaceAll(RegExp(r'[^0-9+]'), '');
  if (digits.startsWith('+964')) digits = digits.substring(4);
  if (digits.startsWith('00964')) digits = digits.substring(5);
  if (digits.startsWith('964')) digits = digits.substring(3);
  if (digits.startsWith('0')) digits = digits.substring(1);
  if (!RegExp(r'^7[0-9]{9}$').hasMatch(digits)) return null;
  return '+964$digits';
}
