import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'auth_session.dart';
import 'server_config.dart';

/// Cliente de sincronización para plataformas nativas (Android/Windows):
/// se conecta al servidor HogarQuest usando HTTP + SSE.
///
/// Prueba las direcciones de [ServerConfig.candidateUrls] en orden y recuerda
/// la primera que responda, así funciona en la nube o en la red local.
///
/// Todas las llamadas de red tienen un timeout total: si el servidor no
/// responde a tiempo, se asume offline y la app sigue funcionando con la
/// caché local en lugar de congelarse esperando la respuesta.
class SyncClient {
  bool _listening = false;
  bool _conectandoSse = false;
  void Function()? _onRemote;
  void Function()? _onReconnect;
  String? _baseActiva;

  Future<String?> encontrarBase() => _encontrarBase().timeout(
    const Duration(seconds: 8),
    onTimeout: () => null,
  );

  Future<String?> _encontrarBase() async {
    if (_baseActiva != null) return _baseActiva;
    const intentos = 2;
    for (int i = 0; i < intentos; i++) {
      for (final url in ServerConfig.candidateUrls) {
        HttpClient? client;
        try {
          client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
          final req = await client.getUrl(Uri.parse('$url/health'));
          final res = await req.close();
          await res.drain();
          if (res.statusCode == 200) {
            _baseActiva = url;
            ServerConfig.activaUrl = url;
            return url;
          }
        } catch (_) {
          // Sin respuesta: probamos la siguiente URL.
        } finally {
          client?.close(force: true);
        }
      }
      if (i < intentos - 1) {
        await Future.delayed(const Duration(seconds: 1));
      }
    }
    return null;
  }

  Future<Map<String, dynamic>?> fetchDb() =>
      _fetchDb().timeout(const Duration(seconds: 12), onTimeout: () => null);

  Future<Map<String, dynamic>?> _fetchDb() async {
    const intentos = 2;
    for (int i = 0; i < intentos; i++) {
      final base = await encontrarBase();
      if (base == null) {
        if (i < intentos - 1) {
          await Future.delayed(const Duration(seconds: 1));
          continue;
        }
        return null;
      }
      HttpClient? client;
      try {
        client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
        final req = await client.getUrl(Uri.parse('$base/api/db'));
        final token = await AuthSession.readToken();
        if (token != null) req.headers.set('Authorization', 'Bearer $token');
        final res = await req.close();
        final body = await res.transform(utf8.decoder).join();
        if (res.statusCode == 200 && body.isNotEmpty) {
          final decoded = jsonDecode(body);
          if (decoded is Map) return Map<String, dynamic>.from(decoded);
        }
      } catch (_) {
        // Error de red: se reintentará en la siguiente pasada.
      } finally {
        client?.close(force: true);
      }
      if (i < intentos - 1) {
        await Future.delayed(const Duration(seconds: 1));
      }
    }
    return null;
  }

  Future<Map<String, dynamic>?> loginServerSide(
    String usuario,
    String password,
    String familyCode,
  ) => _loginServerSide(
    usuario,
    password,
    familyCode,
  ).timeout(const Duration(seconds: 10), onTimeout: () => null);

  Future<Map<String, dynamic>?> _loginServerSide(
    String usuario,
    String password,
    String familyCode,
  ) async {
    final base = await encontrarBase();
    if (base == null) return null;
    HttpClient? client;
    try {
      client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
      final req = await client.postUrl(Uri.parse('$base/api/login'));
      req.headers.contentType = ContentType.json;
      req.write(
        jsonEncode({
          'usuario': usuario,
          'password': password,
          'familyCode': familyCode,
        }),
      );
      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      if (body.isNotEmpty) {
        final decoded = jsonDecode(body);
        if (decoded is Map &&
            decoded['ok'] == true &&
            decoded['user'] is Map &&
            res.statusCode == 200) {
          final result = Map<String, dynamic>.from(decoded);
          await _saveSession(result);
          return result;
        }
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {
      // Error de red: se ignora y se devuelve null.
    } finally {
      client?.close(force: true);
    }
    return null;
  }

  Future<Map<String, dynamic>?> firebaseLogin(String idToken) =>
      _postAuth('/api/auth/google/login', {'idToken': idToken});

  Future<Map<String, dynamic>?> registerAccount({
    required String idToken,
    required String userName,
    required String role,
  }) => _postAuth('/api/auth/register', {
    'idToken': idToken,
    'userName': userName,
    'role': role,
  });

  Future<Map<String, dynamic>?> createFamily({
    required String idToken,
    required String userName,
    required String familyName,
  }) => _postAuth('/api/auth/google/family', {
    'idToken': idToken,
    'userName': userName,
    'familyName': familyName,
  });

  Future<Map<String, dynamic>?> joinFamily({
    required String invitationCode,
    required String userName,
    String? pin,
    String? idToken,
  }) => _postAuth('/api/auth/join', {
    'invitationCode': invitationCode,
    'userName': userName,
    'pin': pin,
    'idToken': idToken,
  });

  Future<Map<String, dynamic>?> _postAuth(
    String path,
    Map<String, dynamic> payload,
  ) async {
    final base = await encontrarBase();
    if (base == null) return null;
    HttpClient? client;
    try {
      client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
      final req = await client.postUrl(Uri.parse('$base$path'));
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(payload));
      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      if (body.isEmpty) return null;
      final decoded = jsonDecode(body);
      if (decoded is! Map) return null;
      final result = Map<String, dynamic>.from(decoded);
      if (res.statusCode >= 200 &&
          res.statusCode < 300 &&
          result['ok'] == true) {
        await _saveSession(result);
      }
      return result;
    } catch (_) {
      return null;
    } finally {
      client?.close(force: true);
    }
  }

  Future<void> _saveSession(Map<String, dynamic> result) async {
    final token = result['sessionToken'];
    final familyCode = result['familyCode'];
    if (token is String && familyCode is String) {
      await AuthSession.save(token: token, familyCode: familyCode);
    }
  }

  Future<Map<String, dynamic>?> createInvitation() =>
      _postAuthenticated('/api/auth/invitations', const {});

  Future<Map<String, dynamic>?> approveMember(int memberUserId) =>
      _postAuthenticated('/api/auth/approve', {'memberUserId': memberUserId});

  Future<Map<String, dynamic>?> linkGoogle(String idToken) =>
      _postAuthenticated('/api/auth/link-google', {'idToken': idToken});

  Future<Map<String, dynamic>?> authStatus() =>
      _getAuthenticated('/api/auth/status');

  Future<Map<String, dynamic>?> deleteAccount() => _postAuthenticated(
    '/api/account/delete',
    const {'confirm': true},
  ).timeout(const Duration(seconds: 60), onTimeout: () => null);

  Future<Map<String, dynamic>?> _postAuthenticated(
    String path,
    Map<String, dynamic> payload,
  ) async {
    final base = await encontrarBase();
    final token = await AuthSession.readToken();
    if (base == null || token == null) return null;
    HttpClient? client;
    try {
      client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
      final req = await client.postUrl(Uri.parse('$base$path'));
      req.headers.contentType = ContentType.json;
      req.headers.set('Authorization', 'Bearer $token');
      req.write(jsonEncode(payload));
      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      if (body.isEmpty) return null;
      final decoded = jsonDecode(body);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } catch (_) {
      return null;
    } finally {
      client?.close(force: true);
    }
  }

  Future<Map<String, dynamic>?> _getAuthenticated(String path) async {
    final base = await encontrarBase();
    final token = await AuthSession.readToken();
    if (base == null || token == null) return null;
    HttpClient? client;
    try {
      client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
      final req = await client.getUrl(Uri.parse('$base$path'));
      req.headers.set('Authorization', 'Bearer $token');
      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      if (body.isEmpty) return null;
      final decoded = jsonDecode(body);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } catch (_) {
      return null;
    } finally {
      client?.close(force: true);
    }
  }

  Future<bool> pushDb(Map<String, dynamic> db) =>
      _pushDb(db).timeout(const Duration(seconds: 10), onTimeout: () => false);

  Future<bool> _pushDb(Map<String, dynamic> db) async {
    final base = await encontrarBase();
    if (base == null) return false;
    HttpClient? client;
    try {
      client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
      final req = await client.postUrl(Uri.parse('$base/api/db'));
      req.headers.contentType = ContentType.json;
      final token = await AuthSession.readToken();
      if (token == null) return false;
      req.headers.set('Authorization', 'Bearer $token');
      req.write(jsonEncode(db));
      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200 || body.isEmpty) return false;
      final decoded = jsonDecode(body);
      return decoded is Map && decoded['ok'] == true;
    } catch (_) {
      return false;
    } finally {
      client?.close(force: true);
    }
  }

  /// Escucha notificaciones del servidor vía SSE y llama a [onRemote]
  /// cada vez que otro cliente cambia datos. Se reconecta automáticamente.
  /// Registra el token FCM de este dispositivo para un usuario.
  Future<bool> registrarFcmToken(int userId, String token) => _postJsonResult(
    '/api/register-token',
    {'userId': userId, 'token': token},
  );

  /// Quita el token FCM del usuario (al cerrar sesión).
  Future<void> borrarFcmToken(int userId, String token) => _postJson(
    '/api/register-token',
    {'userId': userId, 'token': token, 'remove': true},
  );

  /// Pide al servidor que envíe un push real al dispositivo del usuario.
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
    return _postJsonResult('/api/notify', payload);
  }

  /// Sincroniza la hora del recordatorio diario del usuario con el server.
  Future<void> enviarRecordatorioConfig(int userId, int minutos, int offset) =>
      _postJson('/api/reminder', {
        'userId': userId,
        'minutos': minutos,
        'offset': offset,
      });

  Future<void> _postJson(String path, Map<String, dynamic> body) async {
    await _postJsonResult(path, body);
  }

  Future<bool> _postJsonResult(String path, Map<String, dynamic> body) async {
    try {
      return await _postJsonImpl(
        path,
        body,
      ).timeout(const Duration(seconds: 10), onTimeout: () => false);
    } catch (_) {
      return false;
    }
  }

  Future<bool> _postJsonImpl(String path, Map<String, dynamic> body) async {
    final base = await encontrarBase();
    if (base == null) return false;
    HttpClient? client;
    try {
      client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
      final req = await client.postUrl(Uri.parse('$base$path'));
      req.headers.contentType = ContentType.json;
      final token = await AuthSession.readToken();
      if (token == null) return false;
      req.headers.set('Authorization', 'Bearer $token');
      req.write(jsonEncode(body));
      final res = await req.close();
      final responseBody = await res.transform(utf8.decoder).join();
      if (res.statusCode < 200 ||
          res.statusCode >= 300 ||
          responseBody.isEmpty) {
        return false;
      }
      final decoded = jsonDecode(responseBody);
      return decoded is Map && decoded['ok'] == true;
    } catch (_) {
      return false;
    } finally {
      client?.close(force: true);
    }
  }

  void listen(void Function() onRemote, {void Function()? onReconnect}) {
    _onRemote = onRemote;
    _onReconnect = onReconnect;
    _listening = true;
    _conectarSse();
  }

  Future<void> _conectarSse() async {
    if (!_listening || _conectandoSse) return;
    _conectandoSse = true;
    final base = await encontrarBase();
    if (base == null) {
      _conectandoSse = false;
      _reconectarEnBreve(const Duration(seconds: 8));
      return;
    }
    HttpClient? client;
    try {
      client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
      final ticketReq = await client
          .postUrl(Uri.parse('$base/api/events/ticket'))
          .timeout(const Duration(seconds: 5));
      ticketReq.headers.contentType = ContentType.json;
      final token = await AuthSession.readToken();
      if (token == null) {
        client.close(force: true);
        _conectandoSse = false;
        return;
      }
      ticketReq.headers.set('Authorization', 'Bearer $token');
      final ticketRes = await ticketReq.close();
      final ticketBody = await ticketRes.transform(utf8.decoder).join();
      if (ticketRes.statusCode != 200) {
        client.close(force: true);
        _conectandoSse = false;
        _reconectarEnBreve(const Duration(seconds: 8));
        return;
      }
      final ticketJson = jsonDecode(ticketBody) as Map<String, dynamic>;
      final ticket = ticketJson['ticket'] as String;
      final req = await client
          .getUrl(Uri.parse('$base/api/events?ticket=$ticket'))
          .timeout(const Duration(seconds: 5));
      req.headers.set('Accept', 'text/event-stream');

      final res = await req.close();
      if (!_listening) {
        client.close(force: true);
        _conectandoSse = false;
        return;
      }
      _onReconnect?.call();
      res.listen(
        (chunk) => _onRemote?.call(),
        onDone: () {
          client?.close(force: true);
          _conectandoSse = false;
          _reconectar();
        },
        onError: (Object _) {
          client?.close(force: true);
          _conectandoSse = false;
          _reconectar();
        },
      );
    } on TimeoutException {
      client?.close(force: true);
      _conectandoSse = false;
      _reconectarEnBreve(const Duration(seconds: 8));
    } catch (_) {
      client?.close(force: true);
      _conectandoSse = false;
      _reconectar();
    }
  }

  void _reconectar() => _reconectarEnBreve(const Duration(seconds: 2));

  void _reconectarEnBreve(Duration espera) {
    if (!_listening) return;
    Future.delayed(espera, _conectarSse);
  }
}
