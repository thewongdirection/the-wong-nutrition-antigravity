import 'dart:convert';

/// Writes JSON values in one fixed form, so the same data always gives the
/// same text on every platform: object keys sorted, no whitespace, and whole
/// numbers without a fraction (the Dart VM writes 5.0 where the web writes 5).
class CanonicalJson {
  CanonicalJson._();

  static const int _maxSafeInteger = 9007199254740992;

  static String encode(Object? value) {
    final out = StringBuffer();
    _write(value, out);
    return out.toString();
  }

  static void _write(Object? value, StringBuffer out) {
    if (value == null || value is bool) {
      out.write(value);
    } else if (value is num) {
      out.write(_number(value));
    } else if (value is String) {
      out.write(jsonEncode(value));
    } else if (value is List) {
      out.write('[');
      for (var i = 0; i < value.length; i++) {
        if (i > 0) out.write(',');
        _write(value[i], out);
      }
      out.write(']');
    } else if (value is Map) {
      final keys = [for (final key in value.keys) key as String]..sort();
      out.write('{');
      for (var i = 0; i < keys.length; i++) {
        if (i > 0) out.write(',');
        out
          ..write(jsonEncode(keys[i]))
          ..write(':');
        _write(value[keys[i]], out);
      }
      out.write('}');
    } else {
      throw ArgumentError('Not a JSON value');
    }
  }

  static String _number(num value) {
    if (!value.isFinite) throw ArgumentError('Not a JSON number');
    final isWhole = value == value.truncateToDouble() && value.abs() < _maxSafeInteger;
    return isWhole ? value.toInt().toString() : value.toString();
  }
}
