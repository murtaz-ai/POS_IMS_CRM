import 'package:intl/intl.dart';

/// Decimal-safe monetary value object backed by integer minor units
/// (e.g. 100 minor units = 1.00 PKR).
///
/// All financial, tax, discount, COGS, and ledger calculations use integer
/// arithmetic with half-up rounding to eliminate floating-point drift.
class Money implements Comparable<Money> {
  const Money(this.minorUnits);

  static const Money zero = Money(0);

  /// Integer minor units (e.g., paisa / cents).
  final int minorUnits;

  /// Parses a user-entered decimal string (e.g. "1250.50", "-50", "99.5")
  /// into exact minor units without using `double`.
  factory Money.parse(String input, {int decimals = 2}) {
    final cleaned = input.trim().replaceAll(',', '');
    if (cleaned.isEmpty) {
      throw FormatException('Monetary value cannot be empty.');
    }
    final negative = cleaned.startsWith('-');
    final unsigned = negative ? cleaned.substring(1) : cleaned;
    final parts = unsigned.split('.');
    if (parts.length > 2) {
      throw FormatException('Invalid monetary format: "$input"');
    }
    final wholeStr = parts[0].isEmpty ? '0' : parts[0];
    final fracStr = parts.length == 2 ? parts[1] : '';
    if (!RegExp(r'^\d+$').hasMatch(wholeStr) ||
        (fracStr.isNotEmpty && !RegExp(r'^\d+$').hasMatch(fracStr))) {
      throw FormatException('Invalid monetary format: "$input"');
    }

    final factor = _pow10(decimals);
    final whole = int.parse(wholeStr) * factor;

    var frac = 0;
    if (fracStr.isNotEmpty) {
      if (fracStr.length <= decimals) {
        frac = int.parse(fracStr.padRight(decimals, '0'));
      } else {
        final kept = int.parse(fracStr.substring(0, decimals));
        final roundDigit = int.parse(fracStr[decimals]);
        frac = roundDigit >= 5 ? kept + 1 : kept;
      }
    }

    final total = whole + frac;
    return Money(negative ? -total : total);
  }

  /// Attempts to parse [input], returning `null` if invalid.
  static Money? tryParse(String input, {int decimals = 2}) {
    try {
      return Money.parse(input, decimals: decimals);
    } on FormatException {
      return null;
    }
  }

  static int _pow10(int exp) {
    var result = 1;
    for (var i = 0; i < exp; i++) {
      result *= 10;
    }
    return result;
  }

  Money operator +(Money other) => Money(minorUnits + other.minorUnits);
  Money operator -(Money other) => Money(minorUnits - other.minorUnits);
  Money operator -() => Money(-minorUnits);
  Money operator *(int multiplier) => Money(minorUnits * multiplier);

  bool operator <(Money other) => minorUnits < other.minorUnits;
  bool operator <=(Money other) => minorUnits <= other.minorUnits;
  bool operator >(Money other) => minorUnits > other.minorUnits;
  bool operator >=(Money other) => minorUnits >= other.minorUnits;

  bool get isZero => minorUnits == 0;
  bool get isPositive => minorUnits > 0;
  bool get isNegative => minorUnits < 0;

  /// Computes a percentage using basis points (`10000` bps = `100.00%`,
  /// `1700` bps = `17.00%`) with half-up integer rounding.
  Money percentBps(int basisPoints) {
    if (basisPoints == 0 || minorUnits == 0) return Money.zero;
    final sign = (minorUnits < 0) ^ (basisPoints < 0) ? -1 : 1;
    final numerator = minorUnits.abs() * basisPoints.abs();
    final rounded = (numerator + 5000) ~/ 10000;
    return Money(sign * rounded);
  }

  /// Multiplies by a decimal quantity scaled by 1000 (milli-units, e.g. 1.5 kg = 1500)
  /// with half-up rounding.
  Money multiplyMilliQty(int milliQty) {
    if (milliQty == 0 || minorUnits == 0) return Money.zero;
    final sign = (minorUnits < 0) ^ (milliQty < 0) ? -1 : 1;
    final numerator = minorUnits.abs() * milliQty.abs();
    final rounded = (numerator + 500) ~/ 1000;
    return Money(sign * rounded);
  }

  /// Formats as `"Rs. 1,250.00"` (or custom symbol).
  String format({String symbol = 'Rs.', int decimals = 2}) {
    final factor = _pow10(decimals);
    final absUnits = minorUnits.abs();
    final whole = absUnits ~/ factor;
    final frac = absUnits % factor;
    final wholeFormatted = NumberFormat('#,##0', 'en_US').format(whole);
    final fracFormatted = decimals > 0
        ? '.${frac.toString().padLeft(decimals, '0')}'
        : '';
    final prefix = minorUnits < 0 ? '-' : '';
    final sep = symbol.isEmpty ? '' : '$symbol ';
    return '$prefix$sep$wholeFormatted$fracFormatted';
  }

  /// Plain editable decimal string (e.g. `"1250.00"`).
  String toDecimalString({int decimals = 2}) {
    final factor = _pow10(decimals);
    final absUnits = minorUnits.abs();
    final whole = absUnits ~/ factor;
    final frac = absUnits % factor;
    final prefix = minorUnits < 0 ? '-' : '';
    if (decimals == 0) return '$prefix$whole';
    return '$prefix$whole.${frac.toString().padLeft(decimals, '0')}';
  }

  @override
  int compareTo(Money other) => minorUnits.compareTo(other.minorUnits);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Money &&
          runtimeType == other.runtimeType &&
          minorUnits == other.minorUnits;

  @override
  int get hashCode => minorUnits.hashCode;

  @override
  String toString() => format();
}
