import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// PBKDF2-HMAC-SHA256 password hashing utility with per-user random 16-byte salt
/// and constant-time verification.
class PasswordHasher {
  PasswordHasher._();

  static const int _iterations = 100000;
  static const int _keyLengthBytes = 32;
  static const int _saltLengthBytes = 16;

  /// Generates a cryptographically secure random salt encoded as base64.
  static String generateSalt() {
    final rng = Random.secure();
    final bytes = Uint8List.fromList(
      List<int>.generate(_saltLengthBytes, (_) => rng.nextInt(256)),
    );
    return base64Encode(bytes);
  }

  /// Derives a PBKDF2-HMAC-SHA256 hash encoded as base64.
  static String hashPassword(String password, String base64Salt) {
    final saltBytes = base64Decode(base64Salt);
    final passwordBytes = utf8.encode(password);
    final derived = _pbkdf2HmacSha256(
      passwordBytes,
      saltBytes,
      _iterations,
      _keyLengthBytes,
    );
    return base64Encode(derived);
  }

  /// Verifies [password] against [expectedHashBase64] using constant-time comparison.
  static bool verifyPassword(
    String password,
    String base64Salt,
    String expectedHashBase64,
  ) {
    final actual = base64Decode(hashPassword(password, base64Salt));
    final expected = base64Decode(expectedHashBase64);
    if (actual.length != expected.length) return false;
    var diff = 0;
    for (var i = 0; i < actual.length; i++) {
      diff |= actual[i] ^ expected[i];
    }
    return diff == 0;
  }

  static Uint8List _pbkdf2HmacSha256(
    List<int> password,
    List<int> salt,
    int iterations,
    int dkLen,
  ) {
    final hmac = Hmac(sha256, password);
    const hashLen = 32;
    final blockCount = (dkLen + hashLen - 1) ~/ hashLen;
    final output = BytesBuilder(copy: false);

    for (var blockIndex = 1; blockIndex <= blockCount; blockIndex++) {
      final blockSalt = Uint8List(salt.length + 4)
        ..setRange(0, salt.length, salt)
        ..[salt.length] = (blockIndex >> 24) & 0xff
        ..[salt.length + 1] = (blockIndex >> 16) & 0xff
        ..[salt.length + 2] = (blockIndex >> 8) & 0xff
        ..[salt.length + 3] = blockIndex & 0xff;

      var u = Uint8List.fromList(hmac.convert(blockSalt).bytes);
      final t = Uint8List.fromList(u);

      for (var i = 1; i < iterations; i++) {
        u = Uint8List.fromList(hmac.convert(u).bytes);
        for (var j = 0; j < hashLen; j++) {
          t[j] ^= u[j];
        }
      }
      output.add(t);
    }

    return Uint8List.fromList(output.toBytes().sublist(0, dkLen));
  }
}
