// Implementación web de la sincronización HTTP: solo se carga en compilaciones
// web (export condicional en sync_client.dart), por eso usa dart:html.
// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use

import 'dart:convert';
import 'dart:html' as html;

import 'auth_session.dart';
import 'server_config.dart';

/// Cliente de sincronización para Web: habla con el servidor Node que
/// guarda la base de datos compartida y notifica cambios vía SSE.
class SyncClient {
  static String get _base => '${ServerConfig.baseUrl}/api';

  Future<Map<String, dynamic>?> fetchDb() async {
    try {
      final headers = await _authHeaders();
      final req = await html.HttpRequest.request(
        '$_base/db',
        method: 'GET',
        requestHeaders: headers,
      );
      final decoded = jsonDecode(req.responseText!);
      if (decoded is Map &&
          (decoded['usuarios'] is List || decoded['accountDeleted'] == true)) {
        return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}
    return null;
  }

  Future<Map<String, dynamic>?> loginServerSide(
    String usuario,
    String password,
    String familyCode,
  ) async {
    try {
      final req = await html.HttpRequest.request(
        '$_base/login',
        method: 'POST',
        sendData: jsonEncode({
          'usuario': usuario,
          'password': password,
          'familyCode': familyCode,
        }),
        requestHeaders: {'Content-Type': 'application/json'},
      );
      final decoded = jsonDecode(req.responseText!);
      if (decoded is Map && decoded['ok'] == true && decoded['user'] is Map) {
        final result = Map<String, dynamic>.from(decoded);
        await _saveSession(result);
        return result;
      }
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return null;
  }

  Future<Map<String, dynamic>?> firebaseLogin(String idToken) =>
      _postAuth('/auth/google/login', {'idToken': idToken});

  Future<Map<String, dynamic>?> registerAccount({
    required String idToken,
    required String userName,
    required String role,
  }) => _postAuth('/auth/register', {
    'idToken': idToken,
    'userName': userName,
    'role': role,
  });

  Future<Map<String, dynamic>?> createFamily({
    required String idToken,
    required String userName,
    required String familyName,
  }) => _postAuth('/auth/google/family', {
    'idToken': idToken,
    'userName': userName,
    'familyName': familyName,
  });

  Future<Map<String, dynamic>?> joinFamily({
    required String invitationCode,
    required String userName,
    String? pin,
    String? idToken,
  }) => _postAuth('/auth/join', {
    'invitationCode': invitationCode,
    'userName': userName,
    'pin': pin,
    'idToken': idToken,
  });

  Future<Map<String, dynamic>?> _postAuth(
    String path,
    Map<String, dynamic> payload,
  ) async {
    try {
      final req = await html.HttpRequest.request(
        '$_base$path',
        method: 'POST',
        sendData: jsonEncode(payload),
        requestHeaders: {'Content-Type': 'application/json'},
      );
      final decoded = jsonDecode(req.responseText!);
      if (decoded is Map) {
        final result = Map<String, dynamic>.from(decoded);
        if (result['ok'] == true) await _saveSession(result);
        return result;
      }
    } catch (_) {}
    return null;
  }

  Future<void> _saveSession(Map<String, dynamic> result) async {
    final token = result['sessionToken'];
    final familyCode = result['familyCode'];
    if (token is String && familyCode is String) {
      await AuthSession.save(token: token, familyCode: familyCode);
    }
  }

  Future<Map<String, dynamic>?> createInvitation() =>
      _postAuthenticated('/auth/invitations', const {});

  Future<Map<String, dynamic>?> approveMember(int memberUserId) =>
      _postAuthenticated('/auth/approve', {'memberUserId': memberUserId});

  Future<Map<String, dynamic>?> linkGoogle(String idToken) =>
      _postAuthenticated('/auth/link-google', {'idToken': idToken});

  Future<Map<String, dynamic>?> authStatus() =>
      _getAuthenticated('/auth/status');

  Future<Map<String, dynamic>?> deleteAccount() => _postAuthenticated(
    '/account/delete',
    const {'confirm': true},
  ).timeout(const Duration(seconds: 60), onTimeout: () => null);

  Future<Map<String, dynamic>?> _postAuthenticated(
    String path,
    Map<String, dynamic> payload,
  ) async {
    try {
      final req = await html.HttpRequest.request(
        '$_base$path',
        method: 'POST',
        sendData: jsonEncode(payload),
        requestHeaders: {
          'Content-Type': 'application/json',
          ...await _authHeaders(),
        },
      );
      final decoded = jsonDecode(req.responseText!);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>?> _getAuthenticated(String path) async {
    try {
      final req = await html.HttpRequest.request(
        '$_base$path',
        method: 'GET',
        requestHeaders: await _authHeaders(),
      );
      final decoded = jsonDecode(req.responseText!);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, String>> _authHeaders() async {
    final token = await AuthSession.readToken();
    return token == null ? {} : {'Authorization': 'Bearer $token'};
  }

  Future<bool> pushDb(Map<String, dynamic> db) async {
    try {
      final response = await html.HttpRequest.request(
        '$_base/db',
        method: 'POST',
        sendData: jsonEncode(db),
        requestHeaders: {
          'Content-Type': 'application/json',
          ...await _authHeaders(),
        },
      ).timeout(const Duration(seconds: 10));
      if (response.status != 200 || response.responseText == null) {
        return false;
      }
      final decoded = jsonDecode(response.responseText!);
      return decoded is Map && decoded['ok'] == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> registrarFcmToken(int userId, String token) =>
      _postJsonResult('/register-token', {'userId': userId, 'token': token});

  Future<void> borrarFcmToken(int userId, String token) => _postJson(
    '/register-token',
    {'userId': userId, 'token': token, 'remove': true},
  );

  Future<bool> enviarPushFcm(
    int userId,
    String titulo,
    String cuerpo, [
    Map<String, String>? data,
    String? notificationId,
  ]) async {
    final payload = <String, dynamic>{
      'userId': userId,
      'title': titulo,
      'body': cuerpo,
    };
    if (data != null) payload['data'] = data;
    if (notificationId != null) payload['notificationId'] = notificationId;
    return _postJsonResult('/notify', payload);
  }

  Future<void> enviarRecordatorioConfig(int userId, int minutos, int offset) =>
      _postJson('/reminder', {
        'userId': userId,
        'minutos': minutos,
        'offset': offset,
      });

  Future<void> _postJson(String path, Map<String, dynamic> body) async {
    await _postJsonResult(path, body);
  }

  Future<bool> _postJsonResult(String path, Map<String, dynamic> body) async {
    try {
      final response = await html.HttpRequest.request(
        '$_base$path',
        method: 'POST',
        sendData: jsonEncode(body),
        requestHeaders: {
          'Content-Type': 'application/json',
          ...await _authHeaders(),
        },
      ).timeout(const Duration(seconds: 10));
      if (response.status == null ||
          response.status! < 200 ||
          response.status! >= 300 ||
          response.responseText == null) {
        return false;
      }
      final decoded = jsonDecode(response.responseText!);
      return decoded is Map && decoded['ok'] == true;
    } catch (_) {
      return false;
    }
  }

  void listen(void Function() onRemote, {void Function()? onReconnect}) {
    _connectEvents(onRemote, onReconnect);
  }

  Future<void> _connectEvents(
    void Function() onRemote,
    void Function()? onReconnect,
  ) async {
    try {
      final req = await html.HttpRequest.request(
        '$_base/events/ticket',
        method: 'POST',
        sendData: '{}',
        requestHeaders: {
          'Content-Type': 'application/json',
          ...await _authHeaders(),
        },
      );
      final decoded = jsonDecode(req.responseText!);
      if (decoded is! Map || decoded['ticket'] is! String) return;
      final es = html.EventSource(
        '$_base/events?ticket=${Uri.encodeQueryComponent(decoded['ticket'] as String)}',
      );
      es.onOpen.listen((_) => onReconnect?.call());
      es.onMessage.listen((_) => onRemote());
    } catch (_) {}
  }
}
