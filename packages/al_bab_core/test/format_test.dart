import 'package:al_bab_core/src/format.dart';
import 'package:al_bab_core/src/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('normalizes Iraqi phone numbers', () {
    expect(normalizeIraqiPhone('07701234567'), '+9647701234567');
    expect(normalizeIraqiPhone('+964 770 123 4567'), '+9647701234567');
    expect(normalizeIraqiPhone('٠٧٧٠١٢٣٤٥٦٧'), '+9647701234567');
    expect(normalizeIraqiPhone('0123'), isNull);
  });

  test('formats dinars', () {
    expect(formatIqd(10000), '10,000 د.ع');
  });

  test('fee bands match the database rule', () {
    final s = AppSettings.fromRow(null);
    expect(s.feeFor(2.5), 2000);
    expect(s.feeFor(3.2), 3000);
    expect(s.feeFor(20), isNull);
  });
}
