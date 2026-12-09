import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class AuthSession {
  AuthSession._();

  static const _storage = FlutterSecureStorage();
  static const _tokenKey = 'hq_family_session_token';
  static const _familyCodeKey = 'hq_family_code';

  static Future<String?> readToken() => _storage.read(key: _tokenKey);

  static Future<String?> readFamilyCode() => _storage.read(key: _familyCodeKey);

  static Future<void> save({
    required String token,
    required String familyCode,
  }) async {
    await _storage.write(key: _tokenKey, value: token);
    await _storage.write(key: _familyCodeKey, value: familyCode);
  }

  static Future<void> clear() async {
    await _storage.delete(key: _tokenKey);
    await _storage.delete(key: _familyCodeKey);
  }
}
