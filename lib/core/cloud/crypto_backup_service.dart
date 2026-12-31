import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';

/// Authenticated backup encryption using salted SHA-256 key derivation,
/// counter-mode keystream XOR, and HMAC-SHA256 integrity tag.
/// Wire format (UTF-8 JSON):
/// `{"v":1,"salt":"<hex>","mac":"<hex>","data":"<base64>"}`.
abstract final class CryptoBackupService {
  static final Random _rng = Random.secure();
  static const int _version = 1;

  /// Encrypts [plaintext] with [passphrase] into an authenticated JSON envelope.
  static String encrypt(String plaintext, {required String passphrase}) {
    if (passphrase.isEmpty) {
      throw ArgumentError('Passphrase cannot be empty.');
    }
    final salt = Uint8List.fromList(List<int>.generate(16, (_) => _rng.nextInt(256)));
    final encKey = _deriveKey(passphrase, salt, 'enc');
    final macKey = _deriveKey(passphrase, salt, 'mac');
    final plainBytes = Uint8List.fromList(utf8.encode(plaintext));
    final cipherBytes = _xorKeystream(plainBytes, encKey, salt);
    final macHex = Hmac(sha256, macKey).convert(cipherBytes).toString();
    return jsonEncode({
      'v': _version,
      'salt': _bytesToHex(salt),
      'mac': macHex,
      'data': base64Encode(cipherBytes),
    });
  }

  /// Verifies HMAC integrity and decrypts an envelope produced by [encrypt].
  static String decrypt(String envelopeJson, {required String passphrase}) {
    if (passphrase.isEmpty) {
      throw ArgumentError('Passphrase cannot be empty.');
    }
    final decoded = jsonDecode(envelopeJson);
    if (decoded is! Map) {
      throw const FormatException('Invalid encrypted backup envelope.');
    }
    final saltHex = (decoded['salt'] ?? '').toString();
    final macHex = (decoded['mac'] ?? '').toString();
    final dataB64 = (decoded['data'] ?? '').toString();
    if (saltHex.isEmpty || macHex.isEmpty || dataB64.isEmpty) {
      throw const FormatException('Incomplete encrypted backup envelope.');
    }
    final salt = _hexToBytes(saltHex);
    final cipherBytes = base64Decode(dataB64);
    final encKey = _deriveKey(passphrase, salt, 'enc');
    final macKey = _deriveKey(passphrase, salt, 'mac');
    final expectedMac = Hmac(sha256, macKey).convert(cipherBytes).toString();
    if (!_constantTimeEquals(expectedMac, macHex)) {
      throw StateError('Backup integrity check failed (wrong key or tampered file).');
    }
    final plainBytes = _xorKeystream(cipherBytes, encKey, salt);
    return utf8.decode(plainBytes);
  }

  static List<int> _deriveKey(String passphrase, Uint8List salt, String purpose) {
    final seed = <int>[
      ...utf8.encode(passphrase),
      0x3a,
      ...salt,
      0x3a,
      ...utf8.encode(purpose),
    ];
    // 256 rounds of salted SHA-256 stretching (fast on mobile, resists trivial guessing)
    var digest = sha256.convert(seed).bytes;
    for (var i = 0; i < 255; i++) {
      digest = sha256.convert([...digest, ...salt, i & 0xff]).bytes;
    }
    return digest;
  }

  static Uint8List _xorKeystream(List<int> input, List<int> key, Uint8List salt) {
    final out = Uint8List(input.length);
    var offset = 0;
    var counter = 0;
    while (offset < input.length) {
      final counterBytes = [
        (counter >>> 24) & 0xff,
        (counter >>> 16) & 0xff,
        (counter >>> 8) & 0xff,
        counter & 0xff,
      ];
      final block = sha256.convert([...key, ...salt, ...counterBytes]).bytes;
      for (var i = 0; i < block.length && offset < input.length; i++, offset++) {
        out[offset] = input[offset] ^ block[i];
      }
      counter++;
    }
    return out;
  }

  static String _bytesToHex(List<int> bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  static Uint8List _hexToBytes(String hex) {
    final out = Uint8List(hex.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}

