import 'dart:convert';
import 'dart:isolate';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

import 'models.dart';

/// Proteção dos cadernos por senha.
///
/// A senha nunca é guardada. Dela se deriva uma chave (PBKDF2-SHA256)
/// que cifra o conteúdo das páginas com AES-256-GCM, no aparelho e na
/// nuvem. Sem a senha, o conteúdo não pode ser lido — nem por quem
/// administra o Firebase.
class Vault {
  /// Iterações do PBKDF2 (os testes usam menos para rodar rápido).
  static int defaultIterations = 120000;
  static const _checkText = 'notesync-ok';
  static final _aes = AesGcm.with256bits();
  static const _nonceLen = 12;
  static const _macLen = 16;

  static List<int> _randomBytes(int n) {
    final r = Random.secure();
    return List<int>.generate(n, (_) => r.nextInt(256));
  }

  /// Deriva a chave em outro isolate para não travar a interface.
  static Future<SecretKey> deriveKey(String password, String saltB64, int iterations) async {
    final salt = base64Decode(saltB64);
    final bytes = await Isolate.run(() async {
      final kdf = Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: iterations, bits: 256);
      final k = await kdf.deriveKeyFromPassword(password: password, nonce: salt);
      return k.extractBytes();
    });
    return SecretKey(bytes);
  }

  /// Cria a proteção para uma nova senha.
  static Future<(LockInfo, SecretKey)> create(String password, {int? iterations}) async {
    final it = iterations ?? defaultIterations;
    final salt = base64Encode(_randomBytes(16));
    final key = await deriveKey(password, salt, it);
    final check = await sealBytes(utf8.encode(_checkText), key);
    return (LockInfo(salt: salt, iterations: it, check: check), key);
  }

  /// Confere a senha. Devolve a chave ou null se a senha estiver errada.
  static Future<SecretKey?> unlock(LockInfo lock, String password) async {
    final key = await deriveKey(password, lock.salt, lock.iterations);
    try {
      final plain = await openBytes(lock.check, key);
      return utf8.decode(plain) == _checkText ? key : null;
    } catch (_) {
      return null;
    }
  }

  static Future<String> sealBytes(List<int> plain, SecretKey key) async {
    final box = await _aes.encrypt(plain, secretKey: key, nonce: _randomBytes(_nonceLen));
    return base64Encode([...box.nonce, ...box.mac.bytes, ...box.cipherText]);
  }

  static Future<List<int>> openBytes(String sealed, SecretKey key) async {
    final raw = base64Decode(sealed);
    if (raw.length < _nonceLen + _macLen) throw const FormatException('dados cifrados inválidos');
    final box = SecretBox(
      raw.sublist(_nonceLen + _macLen),
      nonce: raw.sublist(0, _nonceLen),
      mac: Mac(raw.sublist(_nonceLen, _nonceLen + _macLen)),
    );
    return _aes.decrypt(box, secretKey: key);
  }

  static Future<String> seal(Map<String, dynamic> json, SecretKey key) =>
      sealBytes(utf8.encode(jsonEncode(json)), key);

  static Future<Map<String, dynamic>> open(String sealed, SecretKey key) async {
    final plain = await openBytes(sealed, key);
    return Map<String, dynamic>.from(jsonDecode(utf8.decode(plain)) as Map);
  }
}
