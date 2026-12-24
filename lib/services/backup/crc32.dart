/// CRC-32 (IEEE 802.3, the zip and PNG checksum) in plain Dart.
class Crc32 {
  Crc32._();

  static final List<int> _table = List<int>.generate(256, (index) {
    var value = index;
    for (var bit = 0; bit < 8; bit++) {
      value = value.isOdd ? 0xEDB88320 ^ (value >>> 1) : value >>> 1;
    }
    return value;
  }, growable: false);

  static int of(List<int> bytes) {
    var crc = 0xFFFFFFFF;
    for (final byte in bytes) {
      crc = _table[(crc ^ byte) & 0xFF] ^ (crc >>> 8);
    }
    return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
  }

  /// How many characters [hexOf] returns.
  static const int hexLength = 8;

  /// The checksum as eight lower-case hex digits.
  static String hexOf(List<int> bytes) =>
      of(bytes).toRadixString(16).padLeft(hexLength, '0');
}
