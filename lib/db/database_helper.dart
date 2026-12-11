import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'auth_session.dart';
import 'local_database_cache.dart';
import 'photo_store.dart';
import '../models/assignment.dart';
import '../models/badge.dart';
import '../models/castigo.dart';
import '../models/logro.dart';
import '../models/redemption.dart';
import '../models/reto.dart';
import '../models/reward.dart';
import '../models/tarea_catalogo.dart';
import '../models/task.dart';
import '../models/user.dart';
import '../services/gamification_service.dart';
import '../services/security_service.dart';
import 'sync_client.dart';

/// Base de datos compartida vía el servidor Node (REST + SSE).
/// Todos los clientes conectados ven los cambios de los demás al instante.
class DatabaseHelper {
  DatabaseHelper._();
  static final DatabaseHelper instance = DatabaseHelper._();

  static const _boxUsuarios = 'usuarios';
  static const _boxTareas = 'tareas';
  static const _boxAsignaciones = 'asignaciones';
  static const _boxRecompensas = 'recompensas';
  static const _boxCanjes = 'canjes';
  static const _boxInsignias = 'insignias';
  static const _boxLogros = 'logros';
  static const _boxCastigos = 'castigos';
  static const _boxRetos = 'retos';
  static const _boxCatalogos = 'catalogos';
  static const _boxMeta = 'meta';

  final SyncClient _client = SyncClient();
  final Map<String, _Box> _boxes = {};
  bool _cargado = false;
  bool _cuentaEliminadaRemotamente = false;
  bool _reiniciando = false;
  Timer? _debounce;

  /// Verdadero cuando el servidor no responde y se están usando datos locales.
  bool _sinConexion = false;
  bool get sinConexion => _sinConexion;

  Future<String?> get familyCode => AuthSession.readFamilyCode();

  /// Reintenta la sincronización cada cierto tiempo mientras se está sin
  /// conexión, para recuperar automáticamente cuando el servidor vuelve o el
  /// dispositivo recupera internet (sin esperar a reiniciar la app).
  Timer? _reconnectTimer;

  /// Poll periódico del servidor (incluso con conexión activa). El SSE puede
  /// caerse en móviles (app en segundo plano, cambio de red, Doze) y, al no
  /// haber otro mecanismo de arrastre, las solicitudes de los niños (tareas por
  /// aprobar, canjes) dejaban de llegar al padre. Este poll las trae en ~20 s
  /// aunque el SSE esté caído.
  Timer? _pollTimer;

  /// Caché local multiplataforma de la última copia completa de la base.
  Future<LocalDatabaseCache>? _localCacheFuture;

  /// Marcas de borrado ("tombstones"): {box, k, updated_at}. Evitan que un
  /// registro eliminado en un teléfono reaparezca al sincronizar el otro.
  final List<Map> _tombstones = [];

  /// Sella un registro con la hora actual para el merge "último que escribe".
  void _sellar(Map m) {
    m['updated_at'] = DateTime.now().millisecondsSinceEpoch;
  }

  /// Clave estable de un registro para comparar versiones entre dispositivos.
  String _idKey(Map m, String boxName) {
    if (boxName == _boxMeta) return 'k:${m['k'] ?? ''}';
    return 'id:${m['id'] ?? '__noid__'}';
  }

  /// Registra la marca de borrado de un registro que se va a eliminar.
  void _tombstone(String boxName, Map m) {
    _tombstones.removeWhere(
      (t) => t['box'] == boxName && t['k'] == _idKey(m, boxName),
    );
    _tombstones.add({
      'box': boxName,
      'k': _idKey(m, boxName),
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    });
  }

  /// Se invoca cuando otro cliente cambió datos en el servidor.
  VoidCallback? onRemoteChange;
  bool _cargandoDesdeServidor = false;

  _Box _box(String name) => _boxes.putIfAbsent(name, () => _Box());

  Future<void> init() async {
    await _cargarCache(); // muestra datos al instante aunque el servidor tarde
    // Primero sincronizamos con el servidor para recibir tombstones y datos
    // nuevos. Solo después subimos los cambios locales, para no sobrescribir
    // datos remotos más recientes con la caché vieja.
    await _cargarDesdeServidor();
    if (_cargado) await _subirLocal();
    if (!_cuentaEliminadaRemotamente) {
      _migrarContrasenas();
      await _seedIfEmpty();
      await _seedPerfilesSemana();
      await _seedCatalogo();
      _migrarCatalogoCategorias();
      _migrarContrasenas();
      _migrarCategoriasTareas();
      _persistir();
    }
    _client.listen(
      () async {
        await _cargarDesdeServidor();
        onRemoteChange?.call();
      },
      onReconnect: () async {
        // Primero recargamos del servidor (tombstones, datos nuevos) y luego
        // subimos cambios locales, para no sobrescribir datos remotos.
        await _cargarDesdeServidor();
        await _subirLocal();
        onRemoteChange?.call();
      },
    );

    // Poll de respaldo aunque haya conexión (ver nota en _pollTimer).
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 20), (_) async {
      await _cargarDesdeServidor();
      onRemoteChange?.call();
    });
  }

  /// Empuja el estado local al servidor (esperando a que termine).
  Future<void> _subirLocal() async {
    final db = _exportar();
    await _publicarSnapshot(db);
  }

  Future<LocalDatabaseCache> _localCache() =>
      _localCacheFuture ??= LocalDatabaseCache.open();

  Future<String?> _familiaParaSnapshot(Map snapshot) async {
    final code = _codigoFamilia(snapshot) ?? await AuthSession.readFamilyCode();
    final normalized = code?.trim().toUpperCase();
    return normalized == null || normalized.isEmpty ? null : normalized;
  }

  Future<bool> _publicarSnapshot(
    Map<String, dynamic> snapshot, {
    String? familyCode,
  }) async {
    await _guardarCache(snapshot);
    final snapshotFamily = await _familiaParaSnapshot(snapshot);
    final sessionFamily = (await AuthSession.readFamilyCode())
        ?.trim()
        .toUpperCase();
    if (snapshotFamily != null &&
        sessionFamily != null &&
        snapshotFamily != sessionFamily) {
      return false;
    }
    final scope = familyCode ?? snapshotFamily ?? sessionFamily;
    if (scope == null || scope.isEmpty) return false;

    final cache = await _localCache();
    final pendingId = await cache.queueSnapshot(
      familyCode: scope,
      snapshot: snapshot,
    );
    if (!await _client.pushDb(snapshot)) return false;

    await cache.acknowledgeSnapshot(familyCode: scope, id: pendingId);
    await _drenarNotificacionesPendientes(scope);
    return true;
  }

  Future<void> _drenarNotificacionesPendientes([String? familyCode]) async {
    final activeFamily = familyCode ?? await _familiaParaSnapshot(_exportar());
    if (activeFamily == null) return;
    final sessionFamily = (await AuthSession.readFamilyCode())
        ?.trim()
        .toUpperCase();
    if (sessionFamily != null && sessionFamily != activeFamily) return;

    final cache = await _localCache();
    final pending = await cache.pendingNotifications(familyCode: activeFamily);
    for (final notification in pending) {
      final id = notification['id'];
      final userId = notification['userId'];
      final title = notification['title'];
      final body = notification['body'];
      final rawData = notification['data'];
      if (id is! String ||
          userId is! int ||
          title is! String ||
          body is! String ||
          rawData is! Map) {
        throw const FormatException(
          'Una notificación pendiente local no tiene un formato válido.',
        );
      }

      final sent = await _client.enviarPushFcm(
        userId,
        title,
        body,
        Map<String, String>.from(rawData),
        id,
      );
      if (sent) {
        await cache.acknowledgeNotification(familyCode: activeFamily, id: id);
      } else {
        await cache.markNotificationAttempt(familyCode: activeFamily, id: id);
      }
    }
  }

  // --- PUSH (Firebase Cloud Messaging) ------------------------------------

  /// Registra el token FCM de este dispositivo para un usuario en el servidor.
  Future<bool> registrarFcmToken(int userId, String token) =>
      _client.registrarFcmToken(userId, token);

  /// Quita el token FCM del usuario (al cerrar sesión).
  Future<void> borrarFcmToken(int userId, String token) =>
      _client.borrarFcmToken(userId, token);

  /// Pide al servidor que envíe un push real al dispositivo del usuario.
  Future<void> enviarPush(
    int userId,
    String titulo,
    String cuerpo, [
    Map<String, String>? data,
  ]) async {
    final snapshot = _exportar();
    final familyCode = await _familiaParaSnapshot(snapshot);
    if (familyCode == null) return;
    await (await _localCache()).enqueueNotification(
      familyCode: familyCode,
      userId: userId,
      title: titulo,
      body: cuerpo,
      data: data,
    );
    await _publicarSnapshot(snapshot, familyCode: familyCode);
  }

  Future<void> retryPendingNotifications() => _drenarNotificacionesPendientes();

  Future<void> enviarRecordatorioConfig(int userId, int minutos, int offset) =>
      _client.enviarRecordatorioConfig(userId, minutos, offset);

  Future<void> _cargarDesdeServidor() async {
    if (_reiniciando || _cargandoDesdeServidor) return;
    _cargandoDesdeServidor = true;
    try {
      final data = await _client.fetchDb();
      if (data?['accountDeleted'] == true) {
        _sinConexion = false;
        _detenerReintentoConexion();
        await (await _localCache()).clear();
        _boxes.clear();
        _tombstones.clear();
        _cargado = false;
        _cuentaEliminadaRemotamente = true;
        await AuthSession.clear();
        return;
      }
      if (data == null || data.isEmpty) {
        // Servidor sin conexión: usamos la última copia guardada en caché.
        _sinConexion = true;
        if (!_cargado) await _cargarCache();
        _iniciarReintentoConexion();
        return;
      }
      _cuentaEliminadaRemotamente = false;
      _sinConexion = false;
      _detenerReintentoConexion();
      final sessionFamilyCode = (await AuthSession.readFamilyCode())
          ?.trim()
          .toUpperCase();
      final remoteFamilyCode = _codigoFamilia(data)?.trim().toUpperCase();
      final localFamilyCode = _codigoFamilia(_exportar())?.trim().toUpperCase();
      final activeFamilyCode = sessionFamilyCode ?? remoteFamilyCode;
      final cache = await _localCache();
      final pendingSnapshot = activeFamilyCode == null
          ? null
          : await cache.pendingSnapshot(familyCode: activeFamilyCode);
      if (remoteFamilyCode != null && localFamilyCode != remoteFamilyCode) {
        final pendingData = pendingSnapshot?['snapshot'];
        if (pendingData is Map &&
            _codigoFamilia(pendingData)?.trim().toUpperCase() ==
                remoteFamilyCode) {
          _aplicar(pendingData);
          _mezclar(data);
        } else {
          _aplicar(data);
        }
        _cargado = true;
        await _guardarCache();
        if (pendingData is Map) {
          await _publicarSnapshot(_exportar(), familyCode: activeFamilyCode);
        } else {
          await _drenarNotificacionesPendientes(activeFamilyCode);
        }
        return;
      }
      // Se fusiona registro por registro (el más reciente gana) en vez de
      // reemplazar todo: así un cambio local que aún no se ha subido no se
      // pierde al llegar datos remotos de otro dispositivo.
      final victoriaLocal = _mezclar(data);
      _cargado = true;
      await _guardarCache();
      if (victoriaLocal || pendingSnapshot != null) {
        await _publicarSnapshot(_exportar(), familyCode: activeFamilyCode);
      } else {
        await _drenarNotificacionesPendientes(activeFamilyCode);
      }
    } finally {
      _cargandoDesdeServidor = false;
    }
  }

  String? _codigoFamilia(Map data) {
    final meta = data['meta'];
    if (meta is! List) return null;
    for (final item in meta) {
      if (item is Map && item['k'] == 'household_code') {
        final code = item['code'];
        if (code is String && code.isNotEmpty) return code;
      }
    }
    return null;
  }

  void _iniciarReintentoConexion() {
    if (_reconnectTimer?.isActive ?? false) return;
    _reconnectTimer = Timer.periodic(const Duration(seconds: 30), (_) async {
      if (!_sinConexion) {
        _detenerReintentoConexion();
        return;
      }
      final sinConexionAntes = _sinConexion;
      await _cargarDesdeServidor();
      if (!_sinConexion) await _subirLocal();
      // Solo notificamos si el servidor volvió (cambio real de estado), para
      // no disparar recargas pesadas en bucle mientras seguimos sin conexión.
      if (sinConexionAntes && !_sinConexion) onRemoteChange?.call();
    });
  }

  void _detenerReintentoConexion() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
  }

  /// Combina los datos remotos con los locales igual que el servidor: por
  /// cada registro gana el de `updated_at` más reciente (LWW) y los
  /// tombstones de ambos lados se unen. Devuelve true si algún registro
  /// local ganó (el servidor no lo tenía), para que el llamador lo suba.
  bool _mezclar(Map data) {
    var victoriaLocal = false;

    // Unir tombstones de ambos lados (el más reciente por registro gana).
    final tombstones = <String, Map>{
      for (final t in _tombstones) '${t['box']}|${t['k']}': t,
    };
    final borradas = data['deleted'];
    if (borradas is List) {
      for (final t in borradas) {
        if (t is! Map) continue;
        final clave = '${t['box']}|${t['k']}';
        final previo = tombstones[clave];
        if (previo == null ||
            (t['updated_at'] as int? ?? 0) >
                (previo['updated_at'] as int? ?? 0)) {
          tombstones[clave] = Map<String, dynamic>.from(t);
        }
      }
    }
    _tombstones
      ..clear()
      ..addAll(tombstones.values);

    // --- Detección de reset remoto ---
    // Si el servidor tiene un marcador `last_reset` más reciente que el local,
    // significa que otro dispositivo borró todo. Descartamos los datos locales
    // viejos y adoptamos solo los del servidor para evitar que registros que
    // solo existían en este teléfono se "revivan" en el servidor.
    final metaRemote = data['meta'];
    bool resetDetectado = false;
    if (metaRemote is List) {
      for (final entry in metaRemote) {
        if (entry is Map && entry['k'] == 'last_reset') {
          final tsRemoto = (entry['ts'] as int?) ?? 0;
          // El marcador local tiene la forma {'k': 'last_reset', 'ts': ...}.
          final metaLocal = _box(_boxMeta).get('last_reset');
          final tsLocal = (metaLocal?['ts'] as int?) ?? 0;
          if (tsRemoto > tsLocal) {
            resetDetectado = true;
            debugPrint(
              '[sync] RESET remoto detectado (tsRemoto=$tsRemoto > tsLocal=$tsLocal). Descartando datos locales viejos.',
            );
          }
          break;
        }
      }
    }

    if (resetDetectado) {
      // Adoptar SOLO los datos del servidor (incluye Admin + marcador).
      _aplicar(data);
      // No hay victoria local: el servidor ganó.
      return false;
    }

    // Tras un reinicio LOCAL, cualquier registro cuyo updated_at es anterior
    // al reset se descarta aunque el servidor aún lo conserve: evita que
    // datos viejos (ranking mensual, castigos, puntos…) "revivan" en el
    // siguiente pull mientras el servidor procesa los tombstones.
    final lrLocal = _box(_boxMeta).get('last_reset');
    final tsResetLocal = lrLocal is Map ? (lrLocal['ts'] as int? ?? 0) : 0;

    for (final entry in data.entries) {
      if (entry.key == 'deleted') continue;
      final boxName = entry.key;
      final box = _box(boxName);
      final lista = entry.value;
      if (lista is! List) continue;

      final locales = <String, Map>{
        for (final m in box.items) _idKey(m, boxName): m,
      };
      final remotos = <String, Map>{};
      for (final e in lista) {
        if (e is! Map) continue;
        final m = Map<String, dynamic>.from(e);
        remotos[_idKey(m, boxName)] = m;
      }

      // Resolver cada registro: gana el de updated_at más reciente.
      final resueltos = <Map>[];
      for (final entrada in remotos.entries) {
        final remoto = entrada.value;
        // Bloquear usuario "demo": nunca.sync ni crear.
        if (boxName == _boxUsuarios &&
            (remoto['nombre'] as String?)?.toLowerCase() == 'demo') {
          _tombstone(_boxUsuarios, remoto);
          continue;
        }
        // Datos anteriores al último reset local: no reviven.
        if (tsResetLocal > 0 &&
            (remoto['updated_at'] as int? ?? 0) < tsResetLocal) {
          final loc = locales[entrada.key];
          if (loc != null) resueltos.add(loc);
          victoriaLocal = true;
          continue;
        }
        final local = locales[entrada.key];
        if (local != null &&
            (local['updated_at'] as int? ?? 0) >
                (remoto['updated_at'] as int? ?? 0)) {
          resueltos.add(local);
          victoriaLocal = true;
        } else {
          // La foto local es un caché del dispositivo; el servidor no la conoce
          // (es una ruta de archivo local). Si el registro remoto gana,
          // preservamos la foto_local local para que la imagen no desaparezca
          // ni parpadee al sincronizar.
          final ganador = Map<String, dynamic>.from(remoto);
          if (boxName == _boxUsuarios || boxName == _boxRecompensas) {
            final flLocal = local?['foto_local'];
            if (flLocal != null && '$flLocal'.isNotEmpty) {
              ganador['foto_local'] = flLocal;
            }
          }
          if (boxName == _boxUsuarios) {
            // /api/db-public no envía password/salt (por seguridad). El par
            // password+salt es atómico: si el remoto no trae un par completo
            // (o trae solo una mitad), conservamos el par local completo.
            // Nunca se mezcla un password con el salt del otro lado: eso
            // producía hashes inválidos y bloqueaba el login de la cuenta.
            final pwRemoto = ganador['password'];
            final saltRemoto = ganador['salt'];
            final remotoCompleto =
                pwRemoto != null &&
                '$pwRemoto'.isNotEmpty &&
                saltRemoto != null &&
                '$saltRemoto'.isNotEmpty;
            if (!remotoCompleto) {
              final pwLocal = local?['password'];
              final saltLocal = local?['salt'];
              if (pwLocal != null &&
                  '$pwLocal'.isNotEmpty &&
                  saltLocal != null &&
                  '$saltLocal'.isNotEmpty) {
                ganador['password'] = pwLocal;
                ganador['salt'] = saltLocal;
                // El marcador de reset viaja junto con su par.
                final markLocal = local?['password_updated_at'];
                if (markLocal != null) {
                  ganador['password_updated_at'] = markLocal;
                }
              }
            }
          }
          if (boxName == _boxTareas) {
            final estado = ganador['estado'];
            if (estado == null || '$estado'.trim().isEmpty) {
              ganador['estado'] = 'activa';
            }
            if (ganador['created_at'] == null && local?['created_at'] != null) {
              ganador['created_at'] = local!['created_at'];
            }
          }
          resueltos.add(ganador);
        }
      }
      // Los registros locales que el servidor no tiene se conservan.
      for (final loc in locales.values) {
        if (!remotos.containsKey(_idKey(loc, boxName))) {
          resueltos.add(loc);
          victoriaLocal = true;
        }
      }

      // Retos: además del LWW por registro, se UNEN las listas de
      // cumplidos/aprobados/marcas/robados de ambos lados. Sin esto, dos
      // niños que marcan casi a la vez en modo lluvia/frenesí se borran
      // entre sí (la carrera real la gana el que llega primero al servidor).
      if (boxName == _boxRetos) {
        for (var i = 0; i < resueltos.length; i++) {
          final victoria = resueltos[i];
          final key = _idKey(victoria, boxName);
          final local = locales[key];
          final remoto = remotos[key];
          if (local == null || remoto == null) continue;
          final otro = identical(victoria, local) ? remoto : local;
          final unido = _unirReto(victoria, otro);
          if (!identical(unido, victoria)) {
            resueltos[i] = unido;
            victoriaLocal = true;
          }
        }
      }

      // Aplicar tombstones: un borrado (local o remoto) elimina el registro
      // de forma definitiva. Sin esto, un servidor que no aplica los
      // tombstones (o que re-sella el registro al recibir el push) hace que la
      // tarea "reviva" al sincronizar y el usuario la vea de nuevo al reabrir
      // la app. Un borrado explícito siempre gana sobre el registro.
      final vivos = resueltos.where((r) {
        final id = _idKey(r, boxName);
        final clave = '$boxName|$id';
        final d = tombstones[clave];
        if (d == null) return true;
        if (d['permanent'] == true) return false;
        final tsTomb = d['updated_at'] as int? ?? 0;
        // created_at es estable para tareas (el servidor no lo re-firma).
        // Para registros sin created_at (usuarios, etc.) usamos updated_at.
        final tsRegistro =
            r['created_at'] as int? ?? r['updated_at'] as int? ?? 0;
        return tsRegistro > tsTomb;
      }).toList();

      box.items
        ..clear()
        ..addAll(vivos);
    }
    return victoriaLocal;
  }

  /// Combina un reto ganador con el registro del otro lado (mismo id)
  /// uniendo sus colecciones, para no perder marcas ni robos que aún no se
  /// habían sincronizado. Devuelve `victoria` si no había nada nuevo, o un
  /// mapa unido si se agregó contenido.
  Map _unirReto(Map victoria, Map otro) {
    final v = Map<String, dynamic>.from(victoria);
    var cambio = false;

    List<int> leerInts(Map m, String campo) {
      final raw = m[campo];
      if (raw is! List) return const <int>[];
      return [
        for (final e in raw)
          if (int.tryParse(e.toString()) != null) int.tryParse(e.toString())!,
      ];
    }

    for (final campo in const ['cumplidos', 'aprobados']) {
      final a = leerInts(v, campo);
      final b = leerInts(otro, campo);
      if (b.any((x) => !a.contains(x))) {
        v[campo] = [...a, ...b.where((x) => !a.contains(x))];
        cambio = true;
      }
    }

    Map<String, Object?> leerMap(Map m, String campo) {
      final raw = m[campo];
      if (raw is! Map) return {};
      return {for (final e in raw.entries) e.key.toString(): e.value};
    }

    // `tomas` entra en la lista: en lluvia, si dos dispositivos registran
    // tomas distintas para la misma tarea se queda la primera que llegue
    // (el `if` por defecto no pisa lo que ya existe).
    for (final campo in const ['marcas', 'robados', 'acumulados', 'tomas']) {
      final a = leerMap(v, campo);
      final b = leerMap(otro, campo);
      var crecio = false;
      for (final e in b.entries) {
        if (!a.containsKey(e.key)) {
          a[e.key] = e.value;
          crecio = true;
        } else if (campo == 'marcas') {
          // Misma marca en dos dispositivos: queda la más antigua (el
          // registro real de quién fue el primero).
          final ta = int.tryParse('${a[e.key]}');
          final tb = int.tryParse('${e.value}');
          if (ta != null && tb != null && tb < ta) {
            a[e.key] = e.value;
            crecio = true;
          }
        } else if (campo == 'acumulados') {
          // Acumulado: nos quedamos con el mayor (nunca se suma, para no
          // duplicar puntos si el mismo dato viaja dos veces).
          final ta = int.tryParse('${a[e.key]}') ?? 0;
          final tb = int.tryParse('${e.value}') ?? 0;
          if (tb > ta) {
            a[e.key] = e.value;
            crecio = true;
          }
        }
      }
      if (crecio) {
        v[campo] = a;
        cambio = true;
      }
    }

    // Reto finalizado con carreras unidas: el ganador es la marca más
    // antigua (el pago ya ocurrió en cada dispositivo; aquí solo se afina
    // quién se muestra como ganador).
    if ((v['finalizado'] as int? ?? 0) == 1) {
      final marcas = leerMap(v, 'marcas');
      int? mejor;
      int? mejorTs;
      for (final e in marcas.entries) {
        final uid = int.tryParse(e.key);
        final ts = int.tryParse('${e.value}');
        if (uid == null || ts == null) continue;
        if (mejorTs == null || ts < mejorTs) {
          mejorTs = ts;
          mejor = uid;
        }
      }
      if (mejor != null && v['ganador'] != mejor) {
        v['ganador'] = mejor;
        cambio = true;
      }
    }

    return cambio ? v : victoria;
  }

  /// Guarda la copia actual completa de la base en el dispositivo.
  Future<void> _guardarCache([Map<String, dynamic>? snapshot]) async {
    await (await _localCache()).save(snapshot ?? _exportar());
  }

  /// Recupera la última copia guardada (para uso sin conexión).
  Future<void> _cargarCache() async {
    final data = await (await _localCache()).load();
    if (data == null) return;
    _aplicar(data);
    _cargado = true;
  }

  /// Rellena las cajas y tombstones a partir de un mapa completo de la base.
  void _aplicar(Map data) {
    _boxes.clear();
    _tombstones.clear();
    final borradas = data['deleted'];
    if (borradas is List) {
      for (final t in borradas) {
        if (t is Map) _tombstones.add(Map<String, dynamic>.from(t));
      }
    }
    for (final entry in data.entries) {
      if (entry.key == 'deleted') continue;
      final box = _box(entry.key);
      final lista = entry.value;
      if (lista is List) {
        for (final e in lista) {
          if (e is Map) box.items.add(Map<String, dynamic>.from(e));
        }
      }
    }
  }

  /// Serializa todas las cajas + tombstones para guardar/persistir.
  Map<String, dynamic> _exportar() {
    final db = <String, dynamic>{};
    for (final entry in _boxes.entries) {
      db[entry.key] = entry.value.items;
    }
    if (_tombstones.isNotEmpty) db['deleted'] = _tombstones;
    return db;
  }

  /// Convierte contraseñas en texto plano a hash SHA-256 con salt.
  void _migrarContrasenas() {
    final box = _box(_boxUsuarios);
    var cambio = false;
    for (final m in box.items) {
      if (SecurityService.requiereMigracion(m)) {
        final salt = SecurityService.generarSalt();
        m['salt'] = salt;
        m['password'] = SecurityService.hashPassword(
          m['password'] as String,
          salt,
        );
        m['password_updated_at'] = DateTime.now().millisecondsSinceEpoch;
        _sellar(m);
        cambio = true;
      }
    }
    if (cambio) _marcar();
  }

  /// Reglas de heurística para reasignar la categoría de una tarea a partir de
  /// palabras clave en su título. El orden define prioridad (la primera
  /// coincidencia gana).
  static const Map<String, List<String>> _reglasCategoria =
      <String, List<String>>{
        'Escuela': <String>[
          'escuela',
          'colegio',
          'estudiar',
          'estudio',
          'leer',
          'libro',
          'examen',
          'clase',
          'mate',
          'matem',
          'español',
          'espanol',
          'inglés',
          'ingles',
          'lengua',
          'ciencia',
          'historia',
          'cuaderno',
          'deberes',
          'lectura',
          'repasar',
          'investigar',
          'tarea escolar',
        ],
        'Limpieza': <String>[
          'limpiar',
          'limpieza',
          'barrer',
          'trapear',
          'lavar',
          'ordenar',
          'recoger',
          'aspirar',
          'planchar',
          'tender',
          'platos',
          'baño',
          'aseo',
          'basura',
          'sacudir',
          'pulir',
          'organizar',
        ],
        'Ejercicio': <String>[
          'ejercicio',
          'correr',
          'trotar',
          'deporte',
          'gimnas',
          'caminar',
          'yoga',
          'bicicleta',
          'saltar',
          'entrenar',
          'flexion',
          'sentadilla',
          'estiramiento',
          'calentar',
        ],
        'Hogar': <String>[
          'hogar',
          'mercado',
          'super',
          'cocinar',
          'preparar comida',
          'cuidar',
          'mascota',
          'perro',
          'jardín',
          'jardin',
          'regar',
          'planta',
          'recado',
          'mandado',
          'auto',
        ],
        'Salud': <String>[
          'salud',
          'dormir',
          'cepillar',
          'diente',
          'bañar',
          'bañarse',
          'medicina',
          'pastilla',
          'tomar agua',
          'beber agua',
          'fruta',
          'verdura',
          'vegetal',
          'despertar',
          'levantarse',
          'higiene',
          'ducha',
          'descansar',
          'sano',
        ],
      };

  /// Reasigna la categoría de las tareas que se guardaron como 'General' por un
  /// bug anterior (la categoría no se persistía). Usa [_categoriaPorTitulo].
  /// Se ejecuta una sola vez por dispositivo (bandera en la caja 'meta').
  void _migrarCategoriasTareas() {
    final meta = _box(_boxMeta);
    final yaMigrado = meta.items.any(
      (m) => m['k'] == 'migracion_categorias_v1',
    );
    if (yaMigrado) return;

    final box = _box(_boxTareas);
    var cambio = false;
    for (final m in box.items) {
      final cat = m['categoria'] as String? ?? 'General';
      if (cat != 'General') continue;
      final titulo = (m['titulo'] as String?) ?? '';
      final nueva = _categoriaPorTitulo(titulo);
      if (nueva == 'General') continue;
      m['categoria'] = nueva;
      _sellar(m);
      cambio = true;
    }

    meta.items.add(<String, Object?>{
      'k': 'migracion_categorias_v1',
      'version': 1,
      'aplicado': DateTime.now().toIso8601String(),
    });
    cambio = true; // siempre persiste la bandera, aunque no hubiera tareas
    if (cambio) _marcar();
  }

  String _categoriaPorTitulo(String titulo) {
    final t = titulo.toLowerCase();
    for (final entry in _reglasCategoria.entries) {
      for (final p in entry.value) {
        if (t.contains(p)) return entry.key;
      }
    }
    return 'General';
  }

  /// Backfill: asigna categorías e iconos distintivos a las entradas del
  /// catálogo que quedaron sin icono. Se ejecuta una sola vez (v2).
  void _migrarCatalogoCategorias() {
    final meta = _box(_boxMeta);
    final yaMigrado = meta.items.any(
      (m) => m['k'] == 'migracion_catalogo_iconos_v2',
    );
    if (yaMigrado) return;

    const cats = <String, (String, String)>{
      'orar': ('Fe', 'corazon'),
      'leer la biblia': ('Fe', 'libro'),
      'ir a la iglesia': ('Fe', 'casita'),
      'cocinar': ('Responsabilidad', 'olla'),
      'lavar baño': ('Limpieza', 'esponja'),
      'lavar ropa': ('Orden', 'lavadora'),
      'trapear': ('Limpieza', 'trapeo'),
      'organizar patio': ('Orden', 'planta'),
      'organizar nevera': ('Orden', 'etiqueta'),
      'lavar loza': ('Limpieza', 'platos'),
      'arreglar multimueble': ('Responsabilidad', 'llave'),
      'arreglar peinadora': ('Responsabilidad', 'peinadora'),
      'barrer': ('Limpieza', 'escoba'),
      'doblar ropa': ('Orden', 'checklist'),
      'ordenar cuarto': ('Orden', 'basura'),
    };

    final box = _box(_boxCatalogos);
    for (final m in box.items) {
      if ((m['icono'] as String? ?? '').isNotEmpty) continue;
      final titulo = ((m['titulo'] as String?) ?? '').trim().toLowerCase();
      final dato = cats[titulo];
      if (dato == null) continue;
      m['categoria'] = dato.$1;
      m['icono'] = dato.$2;
      _sellar(m);
    }

    meta.items.add(<String, Object?>{
      'k': 'migracion_catalogo_iconos_v2',
      'version': 2,
      'aplicado': DateTime.now().toIso8601String(),
    });
    _marcar();
  }

  void _marcar() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 150), _persistir);
  }

  void _persistir() {
    final db = _exportar();
    // Persist first so a failed network push cannot lose the offline change.
    unawaited(_persistirYSubir(db));
  }

  Future<void> _persistirYSubir(Map<String, dynamic> snapshot) async {
    await _publicarSnapshot(snapshot);
  }

  Future<void> _seedIfEmpty() async {
    final usuarios = _box(_boxUsuarios);
    if (usuarios.isEmpty) {
      await _addConId(
        usuarios,
        _userToMap(
          User(
            id: 0,
            nombre: 'Admin',
            avatar: '👑',
            edad: 0,
            colorTema: 'azul',
            nivel: 1,
            puntos: 0,
            racha: 0,
            password: 'admin123',
            rol: 'admin',
          ),
        ),
      );
    }

    // Nota: no se siembran recompensas de demostración; los datos inician
    // desde 0 y el administrador crea los premios reales de la familia.

    final insignias = _box(_boxInsignias);
    final catalogoInsignias = [
      Badge(
        id: 1,
        nombre: 'Maestro de limpieza',
        descripcion: 'Completaste 10 tareas de limpieza.',
        icono: 'cleaning_services',
        meta: 10,
        metrica: 'limpieza',
      ),
      Badge(
        id: 2,
        nombre: 'Rey de la cocina',
        descripcion: 'Completaste 10 tareas de cocina.',
        icono: 'restaurant',
        meta: 10,
        metrica: 'cocina',
      ),
      Badge(
        id: 3,
        nombre: 'Orden perfecto',
        descripcion: 'Completaste 10 tareas de orden.',
        icono: 'inventory_2',
        meta: 10,
        metrica: 'orden',
      ),
      Badge(
        id: 4,
        nombre: 'Puntual',
        descripcion: 'Completaste 5 tareas antes de la fecha límite.',
        icono: 'schedule',
        meta: 5,
        metrica: 'puntual',
      ),
      Badge(
        id: 5,
        nombre: 'Racha de 7 días',
        descripcion: 'Mantuviste una racha de 7 días.',
        icono: 'local_fire_department',
        meta: 7,
        metrica: 'racha',
      ),
      Badge(
        id: 6,
        nombre: 'Experto del hogar',
        descripcion: 'Alcanzaste el nivel 5.',
        icono: 'emoji_events',
        meta: 5,
        metrica: 'nivel',
      ),
      Badge(
        id: 7,
        nombre: '5 tareas en un día',
        descripcion: 'Completaste 5 tareas en un solo día.',
        icono: 'flash_on',
        meta: 5,
        metrica: 'diarias',
      ),
    ];
    for (final b in catalogoInsignias) {
      final existe = insignias.items.where((m) => m['id'] == b.id).isNotEmpty;
      if (!existe) await _addConId(insignias, _badgeToMap(b));
    }
    await _migrarInsigniasMeta();

    // Logros en camino: metas de progreso que el admin puede editar.
    final logros = _box(_boxLogros);
    final catalogoLogros = [
      Logro(
        id: 1,
        nombre: 'Semana perfecta',
        icono: 'checklist',
        tipo: 'semana_perfecta',
        meta: 7,
      ),
      Logro(
        id: 2,
        nombre: 'Maestro de retos',
        icono: 'flag',
        tipo: 'retos',
        meta: 5,
      ),
      Logro(
        id: 3,
        nombre: 'Racha legendaria',
        icono: 'local_fire_department',
        tipo: 'racha',
        meta: 30,
      ),
      Logro(
        id: 4,
        nombre: 'Coleccionista',
        icono: 'emoji_events',
        tipo: 'insignias',
        meta: 7,
      ),
    ];
    for (final l in catalogoLogros) {
      final existe = logros.items.where((m) => m['id'] == l.id).isNotEmpty;
      if (!existe) await _addConId(logros, _logroToMap(l));
    }
  }

  /// Insignias creadas antes de editarlas no traen `meta`/`metrica`. Les
  /// asignamos los valores que tenían en el catálogo fijo original para que la
  /// lógica de otorgado no cambie. One-shot.
  Future<void> _migrarInsigniasMeta() async {
    final meta = _box(_boxMeta);
    if (meta.items.any((m) => m['k'] == 'migracion_insignias_meta_v1')) {
      return;
    }
    const metas = <int, (int, String)>{
      1: (10, 'limpieza'),
      2: (10, 'cocina'),
      3: (10, 'orden'),
      4: (5, 'puntual'),
      5: (7, 'racha'),
      6: (5, 'nivel'),
      7: (5, 'diarias'),
    };
    final insignias = _box(_boxInsignias);
    for (final m in insignias.items) {
      final id = m['id'];
      final def = metas[id];
      if (def == null) continue;
      if (m['meta'] == null) m['meta'] = def.$1;
      if (m['metrica'] == null) m['metrica'] = def.$2;
      _sellar(m);
    }

    meta.items.add(<String, Object?>{
      'k': 'migracion_insignias_meta_v1',
      'version': 1,
      'aplicado': DateTime.now().toIso8601String(),
    });
    _marcar();
  }

  /// Catálogo por defecto de tareas con sus puntos. Solo se siembra si la caja
  /// está vacía, para que las ediciones del admin se respeten.
  Future<void> _seedCatalogo() async {
    final box = _box(_boxCatalogos);
    if (box.items.isNotEmpty) return;
    const defs = <(String, int, String, String)>[
      ('Orar', 10, 'Fe', 'corazon'),
      ('Leer la Biblia', 10, 'Fe', 'libro'),
      ('Ir a la iglesia', 15, 'Fe', 'casita'),
      ('Cocinar', 8, 'Responsabilidad', 'olla'),
      ('Lavar baño', 7, 'Limpieza', 'esponja'),
      ('Lavar ropa', 6, 'Orden', 'lavadora'),
      ('Trapear', 5, 'Limpieza', 'trapeo'),
      ('Organizar patio', 5, 'Orden', 'planta'),
      ('Organizar nevera', 5, 'Orden', 'etiqueta'),
      ('Lavar loza', 4, 'Limpieza', 'platos'),
      ('Arreglar multimueble', 3, 'Responsabilidad', 'llave'),
      ('Arreglar peinadora', 3, 'Responsabilidad', 'peinadora'),
      ('Barrer', 2, 'Limpieza', 'escoba'),
      ('Doblar ropa', 2, 'Orden', 'checklist'),
      ('Ordenar cuarto', 1, 'Orden', 'basura'),
    ];
    for (final (titulo, puntos, categoria, icono) in defs) {
      await _addConId(
        box,
        _catalogoToMap(
          TareaCatalogo(
            titulo: titulo,
            puntos: puntos,
            categoria: categoria,
            icono: icono,
          ),
        ),
      );
    }
    _marcar();
  }

  Future<void> _seedPerfilesSemana() async {
    final usuarios = _box(_boxUsuarios);
    final tareas = _box(_boxTareas);
    final asignaciones = _box(_boxAsignaciones);
    final meta = _box(_boxMeta);

    // Inicio desde cero: el horario de demostración (Natalia, Emanuel,
    // Sarais y ~42 tareas) solo se regenera si ya existía un seed previo.
    // Instalaciones nuevas y reinicios empiezan con datos en 0.
    if (meta.get('seed_horario') == null) {
      debugPrint(
        '[seed] Saltando: sin seed_horario (los datos inician desde 0)',
      );
      return;
    }

    // Si el usuario administra su propio horario (creó tareas manualmente),
    // NO sembramos: el seed crearía tareas duplicadas que el usuario no pidió.
    final scheduleMode = meta.get('schedule_mode');
    if (scheduleMode is Map && scheduleMode['mode'] == 'manual') {
      debugPrint(
        '[seed] Saltando: schedule_mode=manual (usuario gestiona su propio horario)',
      );
      return;
    }

    // Guardia fuerte: si YA existen tareas para los días de esta semana,
    // NO sembramos. Esto evita que el seed cree tareas duplicadas cuando
    // el usuario ya tiene su propio horario (aunque schedule_mode no esté
    // seteado, por ejemplo en el primer celular después de crear tareas).
    const diasSemana = [
      'domingo',
      'lunes',
      'martes',
      'miercoles',
      'jueves',
      'viernes',
      'sabado',
    ];
    var tareasExistentes = 0;
    for (final m in tareas.items) {
      final dia = m['dia'] as String?;
      if (dia != null && diasSemana.contains(dia)) {
        tareasExistentes++;
      }
    }
    // Si hay 10+ tareas para la semana, el usuario claramente tiene su
    // propio horario: no interferir. (El seed crearía ~42 tareas.)
    if (tareasExistentes >= 10) {
      debugPrint(
        '[seed] Saltando: $tareasExistentes tareas existentes para la semana (usuario gestiona horario)',
      );
      return;
    }

    // Si otro dispositivo hizo "Reiniciar datos" (last_reset más reciente que
    // seed_horario), NO sembramos: el usuario quiere empezar de cero y las
    // tareas/integrantes se re-crean cuando él los vuelva a agregar. Sin este
    // guard, el seed recrearía Natalia, Emanuel, Sarais y 28 tareas al instante.
    final lr = meta.get('last_reset');
    final sh = meta.get('seed_horario');
    if (lr is Map) {
      final tsReset = (lr['ts'] as int?) ?? 0;
      final tsSeed = sh is Map ? ((sh['updated_at'] as int?) ?? 0) : 0;
      if (tsReset > tsSeed) {
        debugPrint(
          '[seed] Saltando: last_reset ($tsReset) > seed_horario ($tsSeed)',
        );
        return;
      }
    }

    // La semana se regenera sola: al cambiar la versión del horario o al
    // empezar una semana nueva (domingo). Solo se crean tareas desde HOY en
    // adelante, así un reinicio a mitad de semana no genera tareas ya
    // vencidas (y por lo tanto no castiga al instante). La semana va de
    // domingo a sábado (domingo = primer día).
    const versionSeed = 6;
    final hoy = DateTime.now();
    final inicioSemana = hoy.subtract(Duration(days: hoy.weekday % 7));
    final claveSemana =
        '${inicioSemana.year}-${inicioSemana.month}-${inicioSemana.day}';
    final semilla = meta.get('seed_horario');

    // Regeneración NO destructiva:
    //  * La limpieza solo ocurre cuando la semana guardada es ANTERIOR a la
    //    actual (empezó un domingo nuevo), y borra únicamente asignaciones
    //    PENDIENTES de semanas pasadas (las completadas quedan como historial).
    //  * Nunca borra asignaciones de la semana actual ni las completadas/
    //    aprobadas, ni tareas (algunas las crea el admin). Así un reinicio a
    //    mitad de semana o un celular con datos viejos NO puede borrar el
    //    trabajo ya hecho.
    //  * Si el marcador falta o la versión cambió pero es la misma semana,
    //    solo se actualiza el marcador y se crea lo que falte (crear es
    //    idempotente: no duplica).
    final inicio = DateTime(
      inicioSemana.year,
      inicioSemana.month,
      inicioSemana.day,
    );

    bool esSemanaAnterior(String? s) {
      if (s is! String) return false;
      final p = s.split('-');
      if (p.length != 3) return false;
      final a = int.tryParse(p[0]);
      final m = int.tryParse(p[1]);
      final d = int.tryParse(p[2]);
      if (a == null || m == null || d == null) return false;
      return DateTime(a, m, d).isBefore(inicio);
    }

    final semanaGuardada = semilla is Map ? semilla['semana'] : null;
    if (esSemanaAnterior(semanaGuardada)) {
      for (var i = asignaciones.items.length - 1; i >= 0; i--) {
        final a = asignaciones.items[i];
        final fa = DateTime.tryParse(a['fecha_asignada'] ?? '');
        final completada = a['completada'] == 1 || a['aprobada'] == 1;
        if (fa != null && fa.isBefore(inicio) && !completada) {
          _tombstone(_boxAsignaciones, a);
          asignaciones.items.removeAt(i);
        }
      }
    }

    // Marcador con hora: así se propaga entre dispositivos (LWW) y la
    // regeneración de otros teléfonos se vuelve inofensiva.
    final registro = {'version': versionSeed, 'semana': claveSemana};
    _sellar(registro);
    meta.put('seed_horario', registro);

    const dias = [
      'domingo',
      'lunes',
      'martes',
      'miercoles',
      'jueves',
      'viernes',
      'sabado',
    ];
    // 0 = domingo … 6 = sábado. Los días anteriores a hoy no se crean.
    final desdeHoy = hoy.weekday % 7;

    int? idUsuario(String nombre) {
      for (final m in usuarios.items) {
        if (m['nombre'] == nombre) return m['id'] as int?;
      }
      return null;
    }

    int? idTarea(String titulo, String dia) {
      for (final m in tareas.items) {
        if (m['titulo'] == titulo && m['dia'] == dia) return m['id'] as int?;
      }
      return null;
    }

    /// Returns true if this (titulo, dia) was explicitly deleted by the user
    /// and should NOT be re-created by the seed.
    bool seedBloqueado(String titulo, String dia) {
      return meta.get('blocked_seed:$titulo:$dia') != null;
    }

    bool tieneAsignacion(int usuarioId, int tareaId) {
      for (final m in asignaciones.items) {
        if (m['usuario_id'] == usuarioId && m['tarea_id'] == tareaId) {
          return true;
        }
      }
      return false;
    }

    Future<int> crearUsuario(String nombre, String avatar) async {
      // Bloquear usuario "demo": nunca crear.
      if (nombre.toLowerCase() == 'demo') return -1;
      final id = idUsuario(nombre);
      if (id != null) return id;
      String colorLibre() {
        final usados = <String>{
          for (final m in usuarios.items)
            if (User.claveColor(m['color_tema'] as String?) != null)
              User.claveColor(m['color_tema'] as String?)!,
        };
        for (final n in User.nombresPaleta) {
          if (!usados.contains(n)) return n;
        }
        return User.nombresPaleta.first;
      }

      return _addConId(
        usuarios,
        _userToMap(
          User(
            nombre: nombre,
            avatar: avatar,
            colorTema: colorLibre(),
            password: '1234',
            rol: 'integrante',
          ),
        ),
      );
    }

    bool tareaNueva = false;

    Future<int?> crearTarea(
      String titulo,
      String descripcion,
      int puntos,
      String dificultad,
      String dia,
    ) async {
      final id = idTarea(titulo, dia);
      if (id != null) {
        tareaNueva = false;
        return id;
      }
      if (seedBloqueado(titulo, dia)) {
        tareaNueva = false;
        return null;
      }
      tareaNueva = true;
      return _addConId(
        tareas,
        _taskToMap(
          Task(
            titulo: titulo,
            descripcion: descripcion,
            puntos: puntos,
            dificultad: dificultad,
            frecuencia: 'semanal',
            dia: dia,
          ),
        ),
      );
    }

    Future<void> asignar(int usuarioId, int tareaId) async {
      if (tieneAsignacion(usuarioId, tareaId)) return;
      debugPrint('[seed:asignar] usuarioId=$usuarioId tareaId=$tareaId');
      await _addConId(
        asignaciones,
        _assignmentToMap(
          Assignment(
            usuarioId: usuarioId,
            tareaId: tareaId,
            fechaAsignada: DateTime.now(),
          ),
        ),
      );
    }

    final nataliaId = await crearUsuario('Natalia', '👩');
    final emanuelId = await crearUsuario('Emanuel', '👦');
    final saraisId = await crearUsuario('Sarais', '👧');

    final ids = <String, int>{
      'Natalia': nataliaId,
      'Emanuel': emanuelId,
      'Sarais': saraisId,
    };

    String dificultad(int puntos) =>
        puntos >= 10 ? 'dificil' : (puntos >= 6 ? 'media' : 'facil');

    Future<void> conjunta(int tareaId) async {
      final existentes = await getAsignacionesPorTarea(tareaId);
      if (existentes.isNotEmpty) return;
      for (final id in ids.values) {
        await asignar(id, tareaId);
      }
    }

    // Distribución semanal de tareas del hogar: [día][niño] -> tareas.
    // Cada tarea: (título, descripción, puntos).
    const planHogar = <String, Map<String, List<(String, String, int)>>>{
      'domingo': {
        'Natalia': [
          ('Cocinar', 'Preparar la comida del día.', 8),
          ('Lavar ropa', 'Lavar la ropa de la semana.', 6),
        ],
        'Emanuel': [
          ('Lavar loza', 'Lavar los platos de las 3 comidas.', 4),
          ('Lavar baño', 'Lavar el baño completo.', 7),
          ('Arreglar peinadora', 'Arreglar las peinadoras.', 3),
        ],
        'Sarais': [
          ('Barrer', 'Barrer el piso de la casa.', 2),
          ('Ordenar cuarto', 'Organizar y ordenar el cuarto.', 1),
          ('Trapear', 'Trapear el piso.', 5),
          ('Doblar ropa', 'Doblar la ropa limpia.', 2),
          ('Arreglar multimueble', 'Arreglar el multimueble.', 3),
        ],
      },
      'lunes': {
        'Natalia': [
          ('Barrer', 'Barrer el piso de la casa.', 2),
          ('Ordenar cuarto', 'Organizar y ordenar el cuarto.', 1),
          ('Organizar patio', 'Organizar el patio.', 5),
        ],
        'Emanuel': [('Cocinar', 'Preparar la comida del día.', 8)],
        'Sarais': [('Lavar loza', 'Lavar los platos de las 3 comidas.', 4)],
      },
      'martes': {
        'Natalia': [
          ('Lavar loza', 'Lavar los platos de las 3 comidas.', 4),
          ('Lavar ropa', 'Lavar la ropa de la semana.', 6),
        ],
        'Emanuel': [
          ('Cocinar', 'Preparar la comida del día.', 8),
          ('Trapear', 'Trapear el piso.', 5),
        ],
        'Sarais': [
          ('Barrer', 'Barrer el piso de la casa.', 2),
          ('Ordenar cuarto', 'Organizar y ordenar el cuarto.', 1),
          ('Doblar ropa', 'Doblar la ropa limpia.', 2),
        ],
      },
      'miercoles': {
        'Natalia': [
          ('Cocinar', 'Preparar la comida del día.', 8),
          ('Arreglar multimueble', 'Arreglar el multimueble.', 3),
          ('Arreglar peinadora', 'Arreglar las peinadoras.', 3),
        ],
        'Emanuel': [
          ('Ordenar cuarto', 'Organizar y ordenar el cuarto.', 1),
          ('Lavar baño', 'Lavar el baño completo.', 7),
        ],
        'Sarais': [
          ('Barrer', 'Barrer el piso de la casa.', 2),
          ('Lavar loza', 'Lavar los platos de las 3 comidas.', 4),
        ],
      },
      'jueves': {
        'Natalia': [
          ('Barrer', 'Barrer el piso de la casa.', 2),
          ('Ordenar cuarto', 'Organizar y ordenar el cuarto.', 1),
          ('Lavar ropa', 'Lavar la ropa de la semana.', 6),
        ],
        'Emanuel': [
          ('Trapear', 'Trapear el piso.', 5),
          ('Organizar nevera', 'Organizar la nevera.', 5),
        ],
        'Sarais': [
          ('Cocinar', 'Preparar la comida del día.', 8),
          ('Lavar loza', 'Lavar los platos de las 3 comidas.', 4),
          ('Doblar ropa', 'Doblar la ropa limpia.', 2),
        ],
      },
      'viernes': {
        'Emanuel': [('Barrer', 'Barrer el piso de la casa.', 2)],
        'Sarais': [
          ('Ordenar cuarto', 'Organizar y ordenar el cuarto.', 1),
          ('Cocinar', 'Preparar la comida del día.', 8),
          ('Lavar loza', 'Lavar los platos de las 3 comidas.', 4),
        ],
        // Natalia: descanso, sin tareas del hogar.
      },
      // 'sabado': DÍA DEL SEÑOR, sin tareas del hogar.
    };

    // --- TAREAS DEL HOGAR (distribución fija por día y niño). ---
    for (var i = desdeHoy; i < dias.length; i++) {
      final dia = dias[i];
      final porPersona = planHogar[dia];
      if (porPersona == null) continue;
      for (final entry in porPersona.entries) {
        final usuarioId = ids[entry.key];
        if (usuarioId == null) continue;
        for (final (titulo, descripcion, puntos) in entry.value) {
          final tareaId = await crearTarea(
            titulo,
            descripcion,
            puntos,
            dificultad(puntos),
            dia,
          );
          if (tareaId != null && tareaNueva) await asignar(usuarioId, tareaId);
        }
      }
    }

    // --- VIDA ESPIRITUAL (todos): oración y Biblia cada día.
    // --- Sábado (DÍA DEL SEÑOR): además, ir a la iglesia. ---
    for (var i = desdeHoy; i < dias.length; i++) {
      final dia = dias[i];
      final oracion = await crearTarea(
        'Orar',
        'Hacer oración en familia.',
        10,
        'facil',
        dia,
      );
      if (oracion != null && tareaNueva) await conjunta(oracion);
      final biblia = await crearTarea(
        'Leer la Biblia',
        'Leer la Biblia en familia.',
        10,
        'facil',
        dia,
      );
      if (biblia != null && tareaNueva) await conjunta(biblia);
      if (dia == 'sabado') {
        final iglesia = await crearTarea(
          'Ir a la iglesia',
          'Asistir al servicio en familia.',
          10,
          'facil',
          dia,
        );
        if (iglesia != null && tareaNueva) await conjunta(iglesia);
      }
    }

    // Si el seed corrió exitosamente, borrar el marcador de reset para que
    // las semanas futuras se generen normalmente.
    meta.remove('last_reset');
  }

  // ---------------------------------------------------------------
  // CONVERSIÓN A/DE MAP
  // ---------------------------------------------------------------
  Map<String, dynamic> _userToMap(User u) {
    return {
      'id': u.id,
      'nombre': u.nombre,
      'avatar': u.avatar,
      'foto': u.foto,
      'foto_local': u.fotoLocal,
      'edad': u.edad,
      'color_tema': u.colorTema,
      'nivel': u.nivel,
      'puntos': u.puntos,
      'puntos_totales': u.puntosTotales,
      'racha': u.racha,
      'fecha_nacimiento': u.fechaNacimiento?.toIso8601String(),
      'insignias_obtenidas': u.insigniasObtenidas,
      // Nunca enviar password/salt vacíos: el servidor solo preserva sus
      // hashes cuando el campo viene ausente (null). Si viajan como '' un
      // dispositivo sin contraseñas locales (p. ej. recién instalado) borra
      // los hashes reales del servidor y nadie puede iniciar sesión.
      if (u.password.isNotEmpty) 'password': u.password,
      if (u.salt.isNotEmpty) 'salt': u.salt,
      'rol': u.rol,
      'activo': u.activo ? 1 : 0,
      'pin': u.pin,
      'mascota': u.mascota,
    };
  }

  User _mapToUser(Map map) {
    final puntos = (map['puntos'] as int?) ?? 0;
    final puntosTotales = _puntosTotales(map, puntos);
    return User(
      id: map['id'] as int?,
      nombre: (map['nombre'] as String?) ?? '',
      avatar: (map['avatar'] as String?) ?? '',
      foto: (map['foto'] as String?) ?? '',
      fotoLocal: (map['foto_local'] as String?) ?? '',
      edad: (map['edad'] as int?) ?? 0,
      colorTema: (map['color_tema'] as String?) ?? '',
      nivel: GamificationService.nivelPara(puntosTotales),
      puntos: puntos,
      puntosTotales: puntosTotales,
      racha: (map['racha'] as int?) ?? 0,
      fechaNacimiento: map['fecha_nacimiento'] != null
          ? DateTime.tryParse(map['fecha_nacimiento'] as String)
          : null,
      password: (map['password'] as String?) ?? '',
      salt: (map['salt'] as String?) ?? '',
      rol: (map['rol'] as String?) ?? 'integrante',
      activo: (map['activo'] as int? ?? 1) == 1,
      pin: (map['pin'] as String?) ?? '',
      insigniasObtenidas: (map['insignias_obtenidas'] as List?)?.cast<int>(),
      mascota: (map['mascota'] as String?) ?? '',
    );
  }

  int _puntosTotales(Map usuario, int puntosDisponibles) {
    final guardados = usuario['puntos_totales'] as int?;
    if (guardados != null) return guardados;

    // Los datos antiguos solo guardaban el saldo; recupera lo gastado y los
    // castigos aún vigentes para migrar el progreso acumulado.
    final usuarioId = usuario['id'];
    final recompensas = _box(_boxRecompensas).items;
    final puntosCanjeados = _box(_boxCanjes).items
        .where((canje) => canje['usuario_id'] == usuarioId)
        .fold<int>(0, (total, canje) {
          final costoGuardado = canje['costo_puntos'] as int?;
          if (costoGuardado != null) return total + costoGuardado;
          final recompensaId = canje['recompensa_id'];
          for (final recompensa in recompensas) {
            if (recompensa['id'] == recompensaId) {
              return total + (recompensa['costo_puntos'] as int? ?? 0);
            }
          }
          return total;
        });
    final castigos = _box(_boxCastigos).items
        .where((castigo) => castigo['usuario_id'] == usuarioId)
        .fold<int>(
          0,
          (total, castigo) => total + (castigo['puntos'] as int? ?? 0),
        );
    return max(0, puntosDisponibles + puntosCanjeados + castigos);
  }

  Map<String, dynamic> _castigoToMap(Castigo c) {
    return {
      'id': c.id,
      'usuario_id': c.usuarioId,
      'motivo': c.motivo,
      'puntos': c.puntos,
      'tipo': c.tipo,
      'tarea_id': c.tareaId,
      'fecha': c.fecha.toIso8601String(),
    };
  }

  Castigo _mapToCastigo(Map map) {
    return Castigo.fromMap(Map<String, Object?>.from(map));
  }

  Map<String, dynamic> _taskToMap(Task t) {
    return {
      'id': t.id,
      'titulo': t.titulo,
      'descripcion': t.descripcion,
      'puntos': t.puntos,
      'dificultad': t.dificultad,
      'fecha_limite': t.fechaLimite?.toIso8601String(),
      'frecuencia': t.frecuencia,
      'estado': t.estado,
      'dia': t.dia,
      'categoria': t.categoria,
      'icono': t.icono,
    };
  }

  Task _mapToTask(Map map) {
    return Task(
      id: map['id'] as int?,
      titulo: (map['titulo'] as String?) ?? '',
      descripcion: (map['descripcion'] as String?) ?? '',
      puntos: (map['puntos'] as int?) ?? 0,
      dificultad: (map['dificultad'] as String?) ?? 'media',
      fechaLimite: map['fecha_limite'] != null
          ? DateTime.tryParse(map['fecha_limite'] as String)
          : null,
      frecuencia: (map['frecuencia'] as String?) ?? 'unica',
      estado: (map['estado'] as String?) ?? 'activa',
      dia: (map['dia'] as String?) ?? '',
      categoria: (map['categoria'] as String?) ?? 'General',
      icono: (map['icono'] as String?) ?? '',
    );
  }

  Map<String, dynamic> _assignmentToMap(Assignment a) {
    return {
      'id': a.id,
      'usuario_id': a.usuarioId,
      'tarea_id': a.tareaId,
      'completada': a.completada ? 1 : 0,
      'aprobada': a.aprobada ? 1 : 0,
      'castigada': a.castigada ? 1 : 0,
      'fecha_completada': a.fechaCompletada?.toIso8601String(),
      'fecha_asignada': a.fechaAsignada?.toIso8601String(),
      'fecha_aprobada': a.fechaAprobada?.toIso8601String(),
      'puntos_otorgados': a.puntosOtorgados,
    };
  }

  Assignment _mapToAssignment(Map map) {
    return Assignment(
      id: map['id'] as int?,
      usuarioId: map['usuario_id'] as int,
      tareaId: map['tarea_id'] as int,
      completada: (map['completada'] as int? ?? 0) == 1,
      aprobada: (map['aprobada'] as int? ?? 0) == 1,
      castigada: (map['castigada'] as int? ?? 0) == 1,
      fechaCompletada: map['fecha_completada'] != null
          ? DateTime.tryParse(map['fecha_completada'] as String)
          : null,
      fechaAsignada: map['fecha_asignada'] != null
          ? DateTime.tryParse(map['fecha_asignada'] as String)
          : null,
      fechaAprobada: map['fecha_aprobada'] != null
          ? DateTime.tryParse(map['fecha_aprobada'] as String)
          : null,
      puntosOtorgados: map['puntos_otorgados'] as int?,
    );
  }

  Map<String, dynamic> _rewardToMap(Reward r) {
    return {
      'id': r.id,
      'nombre': r.nombre,
      'descripcion': r.descripcion,
      'costo_puntos': r.costoPuntos,
      'foto': r.foto,
      'foto_local': r.fotoLocal,
    };
  }

  Reward _mapToReward(Map map) {
    return Reward(
      id: map['id'] as int?,
      nombre: map['nombre'] as String,
      descripcion: (map['descripcion'] as String?) ?? '',
      costoPuntos: (map['costo_puntos'] as int?) ?? 0,
      foto: (map['foto'] as String?) ?? '',
      fotoLocal: (map['foto_local'] as String?) ?? '',
    );
  }

  Map<String, dynamic> _redemptionToMap(Redemption r) {
    return {
      'id': r.id,
      'usuario_id': r.usuarioId,
      'recompensa_id': r.recompensaId,
      'fecha': r.fecha.toIso8601String(),
      'estado': r.estado,
      'recompensa_nombre': r.recompensaNombre,
      'costo_puntos': r.costoPuntos,
    };
  }

  Redemption _mapToRedemption(Map map) {
    return Redemption(
      id: map['id'] as int?,
      usuarioId: map['usuario_id'] as int,
      recompensaId: map['recompensa_id'] as int,
      fecha: DateTime.tryParse(map['fecha'] as String) ?? DateTime.now(),
      estado: (map['estado'] as String?) ?? 'pendiente',
      recompensaNombre: map['recompensa_nombre'] as String?,
      costoPuntos: map['costo_puntos'] as int?,
    );
  }

  Map<String, dynamic> _badgeToMap(Badge b) {
    return {
      'id': b.id,
      'nombre': b.nombre,
      'descripcion': b.descripcion,
      'icono': b.icono,
      'meta': b.meta,
      'metrica': b.metrica,
    };
  }

  Badge _mapToBadge(Map map) {
    return Badge(
      id: map['id'] as int?,
      nombre: map['nombre'] as String,
      descripcion: (map['descripcion'] as String?) ?? '',
      icono: (map['icono'] as String?) ?? 'emoji_events',
      meta: (map['meta'] as int?) ?? 1,
      metrica: (map['metrica'] as String?) ?? 'tareas',
    );
  }

  // ---------------------------------------------------------------
  // USUARIOS
  // ---------------------------------------------------------------
  Future<int> _addConId(_Box box, Map<String, dynamic> map) async {
    final key = box.add(map);
    if (map['id'] == null) map['id'] = key;
    _sellar(map);
    // Al (re)crear un registro se cancela la marca de borrado previa de ese
    // id. Los ids se reusan, y si antes se borró otra tarea con el mismo id el
    // tombstone la ocultaría; al crearla otra vez el usuario debe verla.
    final idKey = 'id:${map['id']}';
    _tombstones.removeWhere((t) => t['k'] == idKey);
    _marcar();
    return key;
  }

  Future<int> insertUsuario(User u) async {
    // Bloquear usuario "demo": nunca crear.
    if (u.nombre.toLowerCase() == 'demo') return -1;
    final box = _box(_boxUsuarios);
    var usuario = u;
    if (User.claveColor(u.colorTema) == null) {
      final integrantes = await getIntegrantes(soloActivos: false);
      usuario = u.copyWith(colorTema: User.colorLibre(integrantes));
    }
    return _addConId(box, _userToMap(_asegurarHash(usuario)));
  }

  Future<List<User>> getUsuarios() async {
    final box = _box(_boxUsuarios);
    return box.items.map(_mapToUser).toList();
  }

  Future<List<User>> getPendingMembers() async {
    final box = _box(_boxUsuarios);
    return box.items
        .where((entry) => entry['approval_status'] == 'pending')
        .map(_mapToUser)
        .toList();
  }

  Future<List<User>> getIntegrantes({
    bool soloActivos = true,
    bool incluirAdmin = false,
  }) async {
    final box = _box(_boxUsuarios);
    return box.items
        .where((m) => incluirAdmin || (m['rol'] as String?) != 'admin')
        .where((m) {
          if (!soloActivos) return true;
          final activo = m['activo'] as int?;
          return activo == null || activo == 1;
        })
        .map(_mapToUser)
        .toList();
  }

  Future<User?> getUserById(int id) async {
    final box = _box(_boxUsuarios);
    for (var i = 0; i < box.items.length; i++) {
      final m = box.items[i];
      if (m['id'] == id) return _mapToUser(m);
    }
    return null;
  }

  Future<User?> login(
    String nombre,
    String password, {
    String familyCode = '',
  }) async {
    try {
      final code = familyCode.trim().isNotEmpty
          ? familyCode.trim()
          : ((await AuthSession.readFamilyCode()) ?? '');
      final response = await _client.loginServerSide(nombre, password, code);
      if (response != null) {
        if (response['ok'] != true || response['user'] is! Map) return null;
        await _cargarDesdeServidor();
        final remoteUser = Map<String, dynamic>.from(response['user'] as Map);
        return await getUserById(remoteUser['id'] as int) ??
            _mapToUser(remoteUser);
      }
    } catch (_) {
      // Sin servidor, se permite el acceso local con la copia del dispositivo.
    }

    final box = _box(_boxUsuarios);
    for (var i = 0; i < box.items.length; i++) {
      final m = box.items[i];
      if (m['nombre'] == nombre) {
        // Un usuario sin el campo 'activo' se considera activo.
        final activo = m['activo'] as int?;
        if (activo != null && activo != 1) return null;
        // Migración: contraseña en texto plano (datos viejos)
        if (SecurityService.requiereMigracion(m)) {
          final salt = SecurityService.generarSalt();
          m['salt'] = salt;
          m['password'] = SecurityService.hashPassword(
            m['password'] as String,
            salt,
          );
          m['password_updated_at'] = DateTime.now().millisecondsSinceEpoch;
          _sellar(m);
          _marcar();
        }
        final salt = (m['salt'] as String?) ?? '';
        if (m['password'] == SecurityService.hashPassword(password, salt)) {
          return _mapToUser(m);
        }
        return null;
      }
    }
    return null;
  }

  Future<Map<String, dynamic>?> loginWithFirebaseToken(String idToken) async {
    final result = await _client.firebaseLogin(idToken);
    if (result == null || result['ok'] != true || result['user'] is! Map) {
      return result;
    }
    await _cargarDesdeServidor();
    return result;
  }

  Future<Map<String, dynamic>?> registerAccount({
    required String idToken,
    required String userName,
    required String role,
  }) =>
      _client.registerAccount(idToken: idToken, userName: userName, role: role);

  Future<Map<String, dynamic>?> createFamilyWithFirebaseToken({
    required String idToken,
    required String userName,
    required String familyName,
  }) async {
    final result = await _client.createFamily(
      idToken: idToken,
      userName: userName,
      familyName: familyName,
    );
    if (result != null && result['ok'] == true) {
      await _cargarDesdeServidor();
    }
    return result;
  }

  Future<Map<String, dynamic>?> joinFamily({
    required String invitationCode,
    required String userName,
    String? pin,
    String? idToken,
  }) async {
    final result = await _client.joinFamily(
      invitationCode: invitationCode,
      userName: userName,
      pin: pin,
      idToken: idToken,
    );
    if (result != null && result['ok'] == true) {
      await _cargarDesdeServidor();
    }
    return result;
  }

  Future<Map<String, dynamic>?> createFamilyInvitation() =>
      _client.createInvitation();

  Future<Map<String, dynamic>?> approveFamilyMember(int userId) async {
    final result = await _client.approveMember(userId);
    if (result != null && result['ok'] == true) {
      await _cargarDesdeServidor();
    }
    return result;
  }

  Future<Map<String, dynamic>?> linkGoogleToCurrentAccount(String idToken) =>
      _client.linkGoogle(idToken);

  Future<Map<String, dynamic>?> checkAuthStatus() => _client.authStatus();

  Future<Map<String, dynamic>?> eliminarCuenta({
    required int userId,
    required bool esAdmin,
  }) async {
    _reiniciando = true;
    _debounce?.cancel();
    _reconnectTimer?.cancel();
    _pollTimer?.cancel();

    Map<String, dynamic>? response;
    try {
      response = await _client.deleteAccount();
    } catch (_) {
      _reiniciando = false;
      _reanudarPoll();
      rethrow;
    }

    if (response == null || response['ok'] != true) {
      _reiniciando = false;
      _reanudarPoll();
      return response ??
          {
            'ok': false,
            'error':
                'Se necesita conexión al servidor para eliminar la cuenta y sus datos.',
          };
    }

    try {
      final fotosLocales = <String>{};
      final usuarios = _boxes[_boxUsuarios]?.items ?? const [];
      final recompensas = _boxes[_boxRecompensas]?.items ?? const [];
      for (final usuario in usuarios) {
        if (esAdmin || usuario['id'] == userId) {
          final path = usuario['foto_local'] as String?;
          if (path != null && path.isNotEmpty) fotosLocales.add(path);
        }
      }
      if (esAdmin) {
        for (final recompensa in recompensas) {
          final path = recompensa['foto_local'] as String?;
          if (path != null && path.isNotEmpty) fotosLocales.add(path);
        }
      }
      for (final path in fotosLocales) {
        await PhotoStore.eliminarLocal(path);
      }
      await (await _localCache()).clear();
    } finally {
      _boxes.clear();
      _tombstones.clear();
      _cargado = false;
      await AuthSession.clear();
      _reiniciando = false;
      _reanudarPoll();
    }
    return response;
  }

  void _reanudarPoll() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 20), (_) async {
      await _cargarDesdeServidor();
      onRemoteChange?.call();
    });
  }

  Future<void> refreshFromServer() => _cargarDesdeServidor();

  Future<void> clearAuthSession() => AuthSession.clear();

  Future<void> setUsuarioActivo(int id, bool activo) async {
    final box = _box(_boxUsuarios);
    for (var i = 0; i < box.items.length; i++) {
      final m = box.items[i];
      if (m['id'] == id) {
        m['activo'] = activo ? 1 : 0;
        _sellar(m);
        _marcar();
        return;
      }
    }
  }

  /// Restablece la contraseña de un usuario generando un nuevo salt+hash.
  Future<void> setPassword(int id, String nueva) async {
    final box = _box(_boxUsuarios);
    for (var i = 0; i < box.items.length; i++) {
      final m = box.items[i];
      if (m['id'] == id) {
        final salt = SecurityService.generarSalt();
        m['salt'] = salt;
        m['password'] = SecurityService.hashPassword(nueva, salt);
        m['password_updated_at'] = DateTime.now().millisecondsSinceEpoch;
        _sellar(m);
        _marcar();
        return;
      }
    }
  }

  Future<int> updateUsuario(User u) async {
    final box = _box(_boxUsuarios);
    for (var i = 0; i < box.items.length; i++) {
      final m = box.items[i];
      if (m['id'] == u.id) {
        var asegurado = _asegurarHash(u);
        final pwViejo = (m['password'] as String?) ?? '';
        // El formulario de edición manda la contraseña como texto: si cambió,
        // se guarda SIEMPRE como hash con salt nuevo. Nunca se deja texto
        // plano con el salt viejo (rompería el login en todos los
        // dispositivos). Si no cambió, no se toca nada (si _asegurarHash ya
        // re-hasheó un registro viejo sin salt, ese hash es el definitivo).
        if (u.password.isNotEmpty && u.password != pwViejo) {
          final salt = SecurityService.generarSalt();
          asegurado = asegurado.copyWith(
            password: SecurityService.hashPassword(u.password, salt),
            salt: salt,
          );
        }
        final credCambio =
            asegurado.password != pwViejo ||
            asegurado.salt != ((m['salt'] as String?) ?? '');
        final nuevo = _userToMap(asegurado);
        // El servidor solo acepta cambios de credencial con este marcador.
        if (credCambio) {
          nuevo['password_updated_at'] = DateTime.now().millisecondsSinceEpoch;
        } else if (m['password_updated_at'] != null) {
          nuevo['password_updated_at'] = m['password_updated_at'];
        }
        _sellar(nuevo);
        box.items[i] = nuevo;
        _marcar();
        return i;
      }
    }
    return _addConId(box, _userToMap(_asegurarHash(u)));
  }

  /// Aplica hash a la contraseña si aún no tiene salt (nuevo/cambiado).
  User _asegurarHash(User u) {
    if (u.salt.isNotEmpty) return u;
    if (u.password.isEmpty) return u;
    // Nunca re-hashear un valor que ya es un SHA-256 (produciría un
    // hash-del-hash y la cuenta quedaría sin poder iniciar sesión).
    if (SecurityService.esHashSha256(u.password)) return u;
    final salt = SecurityService.generarSalt();
    return u.copyWith(
      password: SecurityService.hashPassword(u.password, salt),
      salt: salt,
    );
  }

  Future<void> deleteUsuario(int id) async {
    final box = _box(_boxUsuarios);
    for (var i = box.items.length - 1; i >= 0; i--) {
      final m = box.items[i];
      if (m['id'] == id) {
        // Delete related assignments
        final asignaciones = _box(_boxAsignaciones);
        for (var j = asignaciones.items.length - 1; j >= 0; j--) {
          final a = asignaciones.items[j];
          if (a['usuario_id'] == id) {
            _tombstone(_boxAsignaciones, a);
            asignaciones.items.removeAt(j);
          }
        }
        // Delete related redemptions
        final canjes = _box(_boxCanjes);
        for (var j = canjes.items.length - 1; j >= 0; j--) {
          final c = canjes.items[j];
          if (c['usuario_id'] == id) {
            _tombstone(_boxCanjes, c);
            canjes.items.removeAt(j);
          }
        }
        _tombstone(_boxUsuarios, m);
        box.items.removeAt(i);
        await _publicarSnapshot(_exportar());
        return;
      }
    }
  }

  // ---------------------------------------------------------------
  // RESPALDO
  // ---------------------------------------------------------------

  /// Devuelve una copia completa de la base de datos local (para respaldo).
  Map<String, dynamic> exportarDb() => _exportar();

  /// Reemplaza la base de datos local por el contenido de un respaldo.
  /// Sella los registros con la hora actual para que, al sincronizar, el
  /// servidor prefiera esta versión (merge "último que escribe").
  Future<void> importarDb(Map<String, dynamic> data) async {
    final nombres = [
      _boxUsuarios,
      _boxTareas,
      _boxAsignaciones,
      _boxRecompensas,
      _boxCanjes,
      _boxInsignias,
      _boxLogros,
      _boxCastigos,
      _boxRetos,
      _boxCatalogos,
      _boxMeta,
    ];
    for (final nombre in nombres) {
      final box = _box(nombre);
      final lista = data[nombre];
      final items = <Map<String, dynamic>>[];
      if (lista is List) {
        for (final raw in lista) {
          if (raw is Map) {
            final copia = Map<String, dynamic>.from(raw);
            _sellar(copia);
            items.add(copia);
          }
        }
      }
      box.items.clear();
      box.items.addAll(items);
    }
    _tombstones.clear();
    final dels = data['deleted'];
    if (dels is List) {
      for (final raw in dels) {
        if (raw is Map) {
          final copia = Map<String, dynamic>.from(raw);
          copia['updated_at'] = DateTime.now().millisecondsSinceEpoch;
          _tombstones.add(copia);
        }
      }
    }
    _cargado = true;
    _migrarContrasenas();
    _persistir();
  }

  /// Borra por completo la base de datos (cajas + tombstones + caché).
  /// Solo mantiene el usuario Admin para que el dueño pueda volver a entrar.
  /// Almacena un marcador `last_reset` en la caja `meta` para que otros
  /// dispositivos que aún tengan datos viejos en local los descarten al
  /// sincronizar (en lugar de fusionarlos y "revivirlos" en el servidor).
  Future<void> reiniciarDatos() async {
    _reiniciando = true;
    _pollTimer?.cancel();
    _reconnectTimer?.cancel();
    _debounce?.cancel();

    // Borrar con tombstones (marcas de borrado): así el borrado se propaga
    // al servidor y a los demás dispositivos en el siguiente pull, en lugar
    // de que los registros "revivan" porque solo se vaciaron las cajas.
    for (final entry in _boxes.entries) {
      for (final item in entry.value.items) {
        _tombstone(entry.key, item);
      }
      entry.value.items.clear();
    }
    // El marcador de reset se guarda DESPUÉS de limpiar: si se guarda antes,
    // este mismo clear lo borra y el seed vuelve a recrear la familia de
    // demostración (el guard de _seedPerfilesSemana depende de él).
    final tsReset = DateTime.now().millisecondsSinceEpoch;
    _box(_boxMeta).put('last_reset', <String, dynamic>{
      'ts': tsReset,
      'updated_at': tsReset,
    });
    // Crear solo el usuario Admin para que pueda entrar de nuevo.
    await _addConId(
      _box(_boxUsuarios),
      _userToMap(
        User(
          id: 0,
          nombre: 'Admin',
          avatar: '👑',
          edad: 0,
          colorTema: 'azul',
          nivel: 1,
          puntos: 0,
          racha: 0,
          password: 'admin123',
          rol: 'admin',
        ),
      ),
    );
    await (await _localCache()).clear();
    _cargado = false;
    // Guardar caché y empujar al servidor de inmediato para que no
    // queden datos viejos que el sync vuelva a mezclar.
    await _publicarSnapshot(_exportar());
    _reiniciando = false;
  }

  // ---------------------------------------------------------------
  // SINCRONIZACIÓN P2P LOCAL (misma red, sin internet)
  // ---------------------------------------------------------------

  /// Estado completo de la base para intercambiar con otro dispositivo en la
  /// misma red local. Reutiliza el formato de `_exportar` (cajas + tombstones
  /// con `updated_at`), de modo que el peer puede fusionarlo con LWW.
  Map<String, dynamic> exportarParaP2P() => _exportar();

  /// Fusiona el estado recibido de otro dispositivo (LWW + tombstones).
  Future<void> mezclarDesdePar(Map<String, dynamic> data) async {
    if (data.isEmpty) return;
    _mezclar(data);
    await _guardarCache();
    onRemoteChange?.call();
  }

  /// Código de hogar que acota la sincronización P2P a la misma familia.
  /// Se genera una vez y se propaga entre dispositivos vía la nube (meta).
  String get householdCode {
    final meta = _box(_boxMeta);
    final v = meta.get('household_code');
    if (v is Map && v['code'] is String && (v['code'] as String).isNotEmpty) {
      return v['code'] as String;
    }
    final code = _generarHouseholdCode();
    final copia = <String, dynamic>{'code': code};
    _sellar(copia);
    meta.put('household_code', copia);
    _marcar();
    return code;
  }

  static String _generarHouseholdCode() {
    final r = Random();
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    return List.generate(6, (_) => chars[r.nextInt(chars.length)]).join();
  }

  // ---------------------------------------------------------------
  // TAREAS
  // ---------------------------------------------------------------
  Future<int> insertTarea(Task t) async {
    final box = _box(_boxTareas);
    final map = _taskToMap(t);
    map['created_at'] ??= DateTime.now().millisecondsSinceEpoch;
    final id = _addConId(box, map);
    // El usuario creó una tarea manualmente: marcar horario como "manual"
    // para que _seedPerfilesSemana() no siga creando tareas automáticas.
    final meta = _box(_boxMeta);
    final existing = meta.get('schedule_mode');
    if (existing is! Map || existing['mode'] != 'manual') {
      final entry = <String, dynamic>{'mode': 'manual'};
      _sellar(entry);
      meta.put('schedule_mode', entry);
    }
    unawaited(_guardarCache());
    return id;
  }

  Future<List<Task>> getTareas() async {
    final box = _box(_boxTareas);
    return box.items.map(_mapToTask).toList();
  }

  Future<List<Task>> getTareasActivas() async {
    final box = _box(_boxTareas);
    return box.items
        .where((m) => m['estado'] == 'activa' || m['estado'] == null)
        .map(_mapToTask)
        .toList();
  }

  Future<Task?> getTareaById(int id) async {
    final box = _box(_boxTareas);
    for (var i = 0; i < box.items.length; i++) {
      final m = box.items[i];
      if (m['id'] == id) return _mapToTask(m);
    }
    return null;
  }

  Future<int> updateTarea(Task t) async {
    final box = _box(_boxTareas);
    for (var i = 0; i < box.items.length; i++) {
      final m = box.items[i];
      if (m['id'] == t.id) {
        final nuevo = _taskToMap(t);
        nuevo['created_at'] = m['created_at'];
        _sellar(nuevo);
        box.items[i] = nuevo;
        _marcar();
        return i;
      }
    }
    return _addConId(box, _taskToMap(t));
  }

  Future<void> deleteTarea(int id) async {
    final box = _box(_boxTareas);
    for (var i = box.items.length - 1; i >= 0; i--) {
      final m = box.items[i];
      if (m['id'] == id) {
        final asignaciones = _box(_boxAsignaciones);
        for (var j = asignaciones.items.length - 1; j >= 0; j--) {
          final a = asignaciones.items[j];
          if (a['tarea_id'] == id) {
            _tombstone(_boxAsignaciones, a);
            asignaciones.items.removeAt(j);
          }
        }
        _tombstone(_boxTareas, m);
        box.items.removeAt(i);
        // Bloquear re-creación automática por _seedPerfilesSemana().
        // Sin esto, al reabrir la app el seed no encuentra la tarea (fue
        // borrada de la caja) y la crea de nuevo con un ID nuevo; la
        // tombstone no la bloquea porque referencia el ID viejo.
        final dia = m['dia'] as String?;
        final titulo = m['titulo'] as String?;
        if (dia != null &&
            dia.isNotEmpty &&
            titulo != null &&
            titulo.isNotEmpty) {
          _box(_boxMeta).put('blocked_seed:$titulo:$dia', <String, dynamic>{
            'ts': DateTime.now().millisecondsSinceEpoch,
          });
        }
        await _publicarSnapshot(_exportar());
        return;
      }
    }
  }

  // ---------------------------------------------------------------
  // ASIGNACIONES
  // ---------------------------------------------------------------
  Future<int> insertAsignacion(Assignment a) async {
    final existing = await getAsignacion(a.usuarioId, a.tareaId);
    if (existing != null) {
      debugPrint(
        '[insertAsignacion] DUPLICADO omitido usuarioId=${a.usuarioId} tareaId=${a.tareaId} existingId=${existing.id}',
      );
      return existing.id!;
    }
    final box = _box(_boxAsignaciones);
    final id = _addConId(box, _assignmentToMap(a));
    debugPrint(
      '[insertAsignacion] NUEVA usuarioId=${a.usuarioId} tareaId=${a.tareaId} newId=$id',
    );
    return id;
  }

  Future<void> eliminarAsignacion(int id) async {
    final box = _box(_boxAsignaciones);
    for (var i = box.items.length - 1; i >= 0; i--) {
      final m = box.items[i];
      if (m['id'] == id) {
        _tombstone(_boxAsignaciones, m);
        box.items.removeAt(i);
        _marcar();
        return;
      }
    }
  }

  Future<int> updateAsignacion(Assignment a) async {
    final box = _box(_boxAsignaciones);
    for (var i = 0; i < box.items.length; i++) {
      final m = box.items[i];
      if (m['usuario_id'] == a.usuarioId && m['tarea_id'] == a.tareaId) {
        final nuevo = _assignmentToMap(a);
        _sellar(nuevo);
        box.items[i] = nuevo;
        _marcar();
        return i;
      }
    }
    return _addConId(box, _assignmentToMap(a));
  }

  Future<List<Assignment>> getAsignacionesDeUsuario(int usuarioId) async {
    final box = _box(_boxAsignaciones);
    return box.items
        .where((m) => m['usuario_id'] == usuarioId)
        .map(_mapToAssignment)
        .toList();
  }

  Future<List<Assignment>> getAsignacionesPorTarea(int tareaId) async {
    final box = _box(_boxAsignaciones);
    return box.items
        .where((m) => m['tarea_id'] == tareaId)
        .map(_mapToAssignment)
        .toList();
  }

  Future<List<Assignment>> getAsignacionesPorAprobar() async {
    final box = _box(_boxAsignaciones);
    return box.items
        .where((m) => m['completada'] == 1 && m['aprobada'] == 0)
        .map(_mapToAssignment)
        .toList();
  }

  Future<Assignment?> getAsignacion(int usuarioId, int tareaId) async {
    final box = _box(_boxAsignaciones);
    for (var i = 0; i < box.items.length; i++) {
      final m = box.items[i];
      if (m['usuario_id'] == usuarioId && m['tarea_id'] == tareaId) {
        return _mapToAssignment(m);
      }
    }
    return null;
  }

  /// Todas las asignaciones de todos los integrantes (para la vista semanal
  /// del admin: saber quién tiene cada tarea).
  Future<List<Assignment>> getTodasLasAsignaciones() async {
    final box = _box(_boxAsignaciones);
    return box.items.map(_mapToAssignment).toList();
  }

  /// Asignaciones no completadas (para detectar tareas vencidas).
  Future<List<Assignment>> getAsignacionesPendientes() async {
    final box = _box(_boxAsignaciones);
    return box.items
        .where((m) => m['completada'] == 0)
        .map(_mapToAssignment)
        .toList();
  }

  Future<List<Assignment>> getAsignacionesAprobadas(int usuarioId) async {
    final box = _box(_boxAsignaciones);
    return box.items
        .where((m) => m['usuario_id'] == usuarioId && m['aprobada'] == 1)
        .map(_mapToAssignment)
        .toList();
  }

  Future<List<Assignment>> getAsignacionesAprobadasDeUsuarioEnRango(
    int usuarioId,
    DateTime inicio,
    DateTime fin,
  ) async {
    final box = _box(_boxAsignaciones);
    return box.items
        .where(
          (m) =>
              m['usuario_id'] == usuarioId &&
              m['aprobada'] == 1 &&
              m['fecha_aprobada'] != null,
        )
        .map(_mapToAssignment)
        .where(
          (a) =>
              a.fechaAprobada != null &&
              !a.fechaAprobada!.isBefore(inicio) &&
              a.fechaAprobada!.isBefore(fin),
        )
        .toList();
  }

  /// Asignaciones aprobadas de todos los integrantes dentro del rango.
  Future<List<Assignment>> getAsignacionesAprobadasEnRango(
    DateTime inicio,
    DateTime fin,
  ) async {
    final box = _box(_boxAsignaciones);
    return box.items
        .where((m) => m['aprobada'] == 1 && m['fecha_aprobada'] != null)
        .map(_mapToAssignment)
        .where(
          (a) =>
              a.fechaAprobada != null &&
              !a.fechaAprobada!.isBefore(inicio) &&
              a.fechaAprobada!.isBefore(fin),
        )
        .toList();
  }

  // ---------------------------------------------------------------
  // RECOMPENSAS
  // ---------------------------------------------------------------
  Future<int> insertRecompensa(Reward r) async {
    final box = _box(_boxRecompensas);
    return _addConId(box, _rewardToMap(r));
  }

  Future<List<Reward>> getRecompensas() async {
    final box = _box(_boxRecompensas);
    return box.items.map(_mapToReward).toList();
  }

  Future<int> updateRecompensa(Reward r) async {
    final box = _box(_boxRecompensas);
    for (var i = 0; i < box.items.length; i++) {
      final m = box.items[i];
      if (m['id'] == r.id) {
        final nuevo = _rewardToMap(r);
        _sellar(nuevo);
        box.items[i] = nuevo;
        _marcar();
        return i;
      }
    }
    return _addConId(box, _rewardToMap(r));
  }

  Future<void> deleteRecompensa(int id) async {
    final box = _box(_boxRecompensas);
    for (var i = box.items.length - 1; i >= 0; i--) {
      final m = box.items[i];
      if (m['id'] == id) {
        _tombstone(_boxRecompensas, m);
        box.items.removeAt(i);
        await _publicarSnapshot(_exportar());
        return;
      }
    }
  }

  // ---------------------------------------------------------------
  // CANJES
  // ---------------------------------------------------------------
  Future<int> insertCanje(Redemption r) async {
    final box = _box(_boxCanjes);
    return _addConId(box, _redemptionToMap(r));
  }

  Future<List<Redemption>> getCanjesDeUsuario(int usuarioId) async {
    final box = _box(_boxCanjes);
    return box.items
        .where((m) => m['usuario_id'] == usuarioId)
        .map(_mapToRedemption)
        .toList();
  }

  Future<List<Redemption>> getCanjes() async {
    final box = _box(_boxCanjes);
    return box.items.map(_mapToRedemption).toList();
  }

  Future<void> updateCanje(Redemption r) async {
    final box = _box(_boxCanjes);
    for (var i = 0; i < box.items.length; i++) {
      final m = box.items[i];
      if (m['id'] == r.id) {
        box.items[i] = _redemptionToMap(r);
        _sellar(box.items[i]);
        _marcar();
        return;
      }
    }
  }

  // ---------------------------------------------------------------
  // INSIGNIAS
  // ---------------------------------------------------------------
  Future<List<Badge>> getInsignias() async {
    final box = _box(_boxInsignias);
    return box.items.map(_mapToBadge).toList();
  }

  Future<List<int>> getInsigniasDeUsuario(int usuarioId) async {
    final box = _box(_boxUsuarios);
    for (var i = 0; i < box.items.length; i++) {
      final m = box.items[i];
      if (m['id'] == usuarioId) {
        final lista = m['insignias_obtenidas'];
        if (lista is List) return lista.cast<int>();
      }
    }
    return [];
  }

  Future<void> otorgarInsignia(int usuarioId, int insigniaId) async {
    final box = _box(_boxUsuarios);
    for (var i = 0; i < box.items.length; i++) {
      final m = box.items[i];
      if (m['id'] == usuarioId) {
        final lista = List<int>.from(m['insignias_obtenidas'] ?? <int>[]);
        if (!lista.contains(insigniaId)) {
          lista.add(insigniaId);
          m['insignias_obtenidas'] = lista;
        }
        _sellar(m);
        _marcar();
        return;
      }
    }
  }

  Future<int> insertInsignia(Badge b) async {
    final box = _box(_boxInsignias);
    return _addConId(box, _badgeToMap(b));
  }

  Future<int> updateInsignia(Badge b) async {
    final box = _box(_boxInsignias);
    for (var i = 0; i < box.items.length; i++) {
      final m = box.items[i];
      if (m['id'] == b.id) {
        final nuevo = _badgeToMap(b);
        _sellar(nuevo);
        box.items[i] = nuevo;
        _marcar();
        return i;
      }
    }
    return _addConId(box, _badgeToMap(b));
  }

  Future<void> deleteInsignia(int id) async {
    final box = _box(_boxInsignias);
    for (var i = box.items.length - 1; i >= 0; i--) {
      final m = box.items[i];
      if (m['id'] == id) {
        _tombstone(_boxInsignias, m);
        box.items.removeAt(i);
        await _publicarSnapshot(_exportar());
        return;
      }
    }
  }

  // ---------------------------------------------------------------
  // LOGROS EN CAMINO (metas de progreso editables por el admin)
  // ---------------------------------------------------------------

  Future<List<Logro>> getLogros() async {
    final box = _box(_boxLogros);
    return box.items.map(_mapToLogro).toList();
  }

  Future<int> insertLogro(Logro l) async {
    final box = _box(_boxLogros);
    return _addConId(box, _logroToMap(l));
  }

  Future<int> updateLogro(Logro l) async {
    final box = _box(_boxLogros);
    for (var i = 0; i < box.items.length; i++) {
      final m = box.items[i];
      if (m['id'] == l.id) {
        final nuevo = _logroToMap(l);
        _sellar(nuevo);
        box.items[i] = nuevo;
        _marcar();
        return i;
      }
    }
    return _addConId(box, _logroToMap(l));
  }

  Future<void> deleteLogro(int id) async {
    final box = _box(_boxLogros);
    for (var i = box.items.length - 1; i >= 0; i--) {
      final m = box.items[i];
      if (m['id'] == id) {
        _tombstone(_boxLogros, m);
        box.items.removeAt(i);
        await _publicarSnapshot(_exportar());
        return;
      }
    }
  }

  Map<String, Object?> _logroToMap(Logro l) {
    return {
      'id': l.id,
      'nombre': l.nombre,
      'icono': l.icono,
      'tipo': l.tipo,
      'meta': l.meta,
    };
  }

  Logro _mapToLogro(Map map) {
    return Logro(
      id: map['id'] as int?,
      nombre: (map['nombre'] as String?) ?? 'Logro',
      icono: (map['icono'] as String?) ?? 'emoji_events',
      tipo: (map['tipo'] as String?) ?? 'tareas',
      meta: (map['meta'] as int?) ?? 1,
    );
  }

  // ---------------------------------------------------------------
  // CASTIGOS
  // ---------------------------------------------------------------
  Future<int> insertCastigo(Castigo c) async {
    final box = _box(_boxCastigos);
    return _addConId(box, _castigoToMap(c));
  }

  Future<List<Castigo>> getCastigos() async {
    final box = _box(_boxCastigos);
    return box.items.map(_mapToCastigo).toList();
  }

  Future<List<Castigo>> getCastigosDeUsuario(int usuarioId) async {
    final box = _box(_boxCastigos);
    return box.items
        .where((m) => m['usuario_id'] == usuarioId)
        .map(_mapToCastigo)
        .toList();
  }

  Future<void> eliminarCastigo(int id) async {
    final box = _box(_boxCastigos);
    for (var i = box.items.length - 1; i >= 0; i--) {
      final m = box.items[i];
      if (m['id'] == id) {
        _tombstone(_boxCastigos, m);
        box.items.removeAt(i);
        _marcar();
        return;
      }
    }
  }

  // ---------------------------------------------------------------
  // CONFIGURACIÓN (meta)
  // ---------------------------------------------------------------

  /// ¿Los castigos automáticos por tareas vencidas están activados?
  Future<bool> getAutoCastigos() async {
    final meta = _box(_boxMeta);
    final item = meta.get('auto_castigos');
    final valor = item?['valor'];
    return valor is bool ? valor : true;
  }

  /// Activa o desactiva los castigos automáticos. Se guarda en `meta` para
  /// que el ajuste se sincronice entre todos los dispositivos.
  Future<void> setAutoCastigos(bool valor) async {
    final meta = _box(_boxMeta);
    final registro = {'k': 'auto_castigos', 'valor': valor};
    _sellar(registro);
    meta.put('auto_castigos', registro);
    _marcar();
  }

  // ---------------------------------------------------------------
  // RETOS
  // ---------------------------------------------------------------
  Map<String, dynamic> _retoToMap(Reto r) {
    // Delegar en el modelo: serializa TODOS los campos, incluidos los del
    // modo (lluvia/frenesí), marcas, robados y ganador. Antes se omitían y
    // todo reto reaparecía como "normal" al recargar.
    return Map<String, dynamic>.from(r.toMap());
  }

  Reto _mapToReto(Map map) {
    return Reto.fromMap(Map<String, Object?>.from(map));
  }

  Future<int> insertReto(Reto r) async {
    final box = _box(_boxRetos);
    return _addConId(box, _retoToMap(r));
  }

  Future<List<Reto>> getRetos() async {
    final box = _box(_boxRetos);
    return box.items.map(_mapToReto).toList();
  }

  Future<void> updateReto(Reto r) async {
    final box = _box(_boxRetos);
    for (var i = 0; i < box.items.length; i++) {
      final m = box.items[i];
      if (m['id'] == r.id) {
        box.items[i] = _retoToMap(r);
        _sellar(box.items[i]);
        _marcar();
        return;
      }
    }
  }

  Future<void> eliminarReto(int id) async {
    final box = _box(_boxRetos);
    for (var i = box.items.length - 1; i >= 0; i--) {
      final m = box.items[i];
      if (m['id'] == id) {
        _tombstone(_boxRetos, m);
        box.items.removeAt(i);
        _marcar();
        return;
      }
    }
  }

  // ---------------------------------------------------------------
  // CATÁLOGO DE TAREAS
  // ---------------------------------------------------------------
  Map<String, dynamic> _catalogoToMap(TareaCatalogo c) {
    return {
      'id': c.id,
      'titulo': c.titulo,
      'puntos': c.puntos,
      'categoria': c.categoria,
      'dificultad': c.dificultad,
      'icono': c.icono,
    };
  }

  TareaCatalogo _mapToCatalogo(Map map) {
    return TareaCatalogo(
      id: map['id'] as int?,
      titulo: (map['titulo'] as String?) ?? '',
      puntos: (map['puntos'] as int?) ?? 0,
      categoria: (map['categoria'] as String?) ?? 'General',
      dificultad: (map['dificultad'] as String?) ?? 'media',
      icono: (map['icono'] as String?) ?? '',
    );
  }

  Future<List<TareaCatalogo>> getCatalogo() async {
    final box = _box(_boxCatalogos);
    return box.items.map(_mapToCatalogo).toList();
  }

  Future<int> insertCatalogo(TareaCatalogo c) async {
    final box = _box(_boxCatalogos);
    return _addConId(box, _catalogoToMap(c));
  }

  Future<int> updateCatalogo(TareaCatalogo c) async {
    final box = _box(_boxCatalogos);
    for (var i = 0; i < box.items.length; i++) {
      final m = box.items[i];
      if (m['id'] == c.id) {
        final nuevo = _catalogoToMap(c);
        _sellar(nuevo);
        box.items[i] = nuevo;
        _marcar();
        return i;
      }
    }
    return _addConId(box, _catalogoToMap(c));
  }

  Future<void> deleteCatalogo(int id) async {
    final box = _box(_boxCatalogos);
    for (var i = box.items.length - 1; i >= 0; i--) {
      final m = box.items[i];
      if (m['id'] == id) {
        _tombstone(_boxCatalogos, m);
        box.items.removeAt(i);
        await _publicarSnapshot(_exportar());
        return;
      }
    }
  }

  // ---------------------------------------------------------------
  // ESTADÍSTICAS
  // ---------------------------------------------------------------
  Future<Map<String, Object?>> getEstadisticas() async {
    final usuarios = _box(_boxUsuarios);
    final tareas = _box(_boxTareas);
    final asignaciones = _box(_boxAsignaciones);
    final canjes = _box(_boxCanjes);

    final integrantes = usuarios.items.where((m) => m['rol'] != 'admin').where((
      m,
    ) {
      final activo = m['activo'] as int?;
      return activo == null || activo == 1;
    }).length;
    final tareasActivas = tareas.items
        .where((m) => m['estado'] == 'activa')
        .length;
    final aprobadas = asignaciones.items
        .where((m) => m['aprobada'] == 1)
        .length;
    final totalPuntos = usuarios.items.fold<int>(0, (sum, m) {
      final puntos = m['puntos'] as int? ?? 0;
      return sum + _puntosTotales(m, puntos);
    });

    return {
      'usuarios': integrantes,
      'tareasActivas': tareasActivas,
      'aprobadas': aprobadas,
      'canjes': canjes.items.length,
      'totalPuntos': totalPuntos,
    };
  }
}

/// Caja en memoria que imita la API de Hive usada por la app.
class _Box {
  final List<Map> items = [];

  /// Asigna un id único por caja (máximo existente + 1). No usa la posición
  /// como id: al borrar registros del medio, dos dispositivos podrían asignar
  /// el mismo id a personas/tareas distintas y el merge los confundiría.
  int add(Map map) {
    items.add(map);
    var maxId = 0;
    for (final m in items) {
      final id = m['id'];
      if (id is int && id > maxId) maxId = id;
    }
    return maxId + 1;
  }

  bool get isEmpty => items.isEmpty;

  void put(dynamic key, Map map) {
    if (key is int && key < items.length) {
      items[key] = map;
    } else {
      items.add({'k': key, ...map});
    }
  }

  Map? get(dynamic key) {
    if (key is int && key < items.length) return items[key];
    for (final m in items) {
      if (m['k'] == key) return m;
    }
    return null;
  }

  void remove(dynamic key) {
    items.removeWhere((m) => m['k'] == key);
  }
}
