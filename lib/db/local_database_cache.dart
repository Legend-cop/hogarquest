import 'dart:convert';
import 'dart:math';

import 'package:hive_flutter/hive_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LocalDatabaseCache {
  LocalDatabaseCache(this._box);

  static const legacyCacheKey = 'hq_db_cache_v1';
  static const _boxName = 'hq_local_database';
  static const _snapshotKey = 'snapshot';
  static const _pendingSnapshotsKey = 'pending_sync_snapshots';
  static const _pendingNotificationsKey = 'pending_push_notifications';
  static Future<void>? _hiveInitialization;
  static final Random _random = Random.secure();
  static int _idSequence = 0;

  final Box<dynamic> _box;

  static Future<LocalDatabaseCache> open() async {
    final initialize = _hiveInitialization ??= Hive.initFlutter();
    await initialize;
    return LocalDatabaseCache(await Hive.openBox<dynamic>(_boxName));
  }

  Future<Map<String, dynamic>?> load() async {
    final cached = _box.get(_snapshotKey);
    if (cached != null) {
      if (cached is! Map) {
        throw const FormatException(
          'La caché local de HogarQuest no es válida.',
        );
      }
      return Map<String, dynamic>.from(cached);
    }

    final preferences = await SharedPreferences.getInstance();
    final legacyJson = preferences.getString(legacyCacheKey);
    if (legacyJson == null || legacyJson.isEmpty) return null;

    final decoded = jsonDecode(legacyJson);
    if (decoded is! Map) {
      throw const FormatException(
        'La caché anterior de HogarQuest no es válida.',
      );
    }
    final snapshot = Map<String, dynamic>.from(decoded);
    await _box.put(_snapshotKey, snapshot);
    await preferences.remove(legacyCacheKey);
    return snapshot;
  }

  Future<void> save(Map<String, dynamic> snapshot) =>
      _box.put(_snapshotKey, snapshot);

  Future<String> queueSnapshot({
    required String familyCode,
    required Map<String, dynamic> snapshot,
  }) async {
    final outbox = _readFamilyMap(_pendingSnapshotsKey);
    final id = _newId('sync');
    outbox[_scope(familyCode)] = {
      'id': id,
      'snapshot': snapshot,
      'queuedAt': DateTime.now().millisecondsSinceEpoch,
    };
    await _box.put(_pendingSnapshotsKey, outbox);
    return id;
  }

  Future<Map<String, dynamic>?> pendingSnapshot({
    required String familyCode,
  }) async {
    final entry = _readFamilyMap(_pendingSnapshotsKey)[_scope(familyCode)];
    if (entry == null) return null;
    if (entry is! Map || entry['snapshot'] is! Map || entry['id'] is! String) {
      throw const FormatException('La cola de sincronización local no es válida.');
    }
    return {
      'id': entry['id'],
      'snapshot': Map<String, dynamic>.from(entry['snapshot'] as Map),
    };
  }

  Future<void> acknowledgeSnapshot({
    required String familyCode,
    required String id,
  }) async {
    final outbox = _readFamilyMap(_pendingSnapshotsKey);
    final key = _scope(familyCode);
    final entry = outbox[key];
    if (entry is! Map || entry['id'] != id) return;
    outbox.remove(key);
    await _writeFamilyMap(_pendingSnapshotsKey, outbox);
  }

  Future<String> enqueueNotification({
    required String familyCode,
    required int userId,
    required String title,
    required String body,
    Map<String, String>? data,
  }) async {
    final outbox = _readFamilyMap(_pendingNotificationsKey);
    final key = _scope(familyCode);
    final rawItems = outbox[key];
    final items = rawItems == null
        ? <Map<String, dynamic>>[]
        : _readItems(rawItems);
    final id = _newId('push');
    items.add({
      'id': id,
      'userId': userId,
      'title': title,
      'body': body,
      'data': data ?? const <String, String>{},
      'attempts': 0,
      'nextAttemptAt': 0,
    });
    outbox[key] = items;
    await _box.put(_pendingNotificationsKey, outbox);
    return id;
  }

  Future<List<Map<String, dynamic>>> pendingNotifications({
    required String familyCode,
    int? now,
  }) async {
    final rawItems = _readFamilyMap(_pendingNotificationsKey)[
        _scope(familyCode)];
    if (rawItems == null) return [];
    final currentTime = now ?? DateTime.now().millisecondsSinceEpoch;
    return _readItems(rawItems)
        .where((item) => (item['nextAttemptAt'] as int? ?? 0) <= currentTime)
        .toList();
  }

  Future<void> markNotificationAttempt({
    required String familyCode,
    required String id,
    int? now,
  }) async {
    final outbox = _readFamilyMap(_pendingNotificationsKey);
    final key = _scope(familyCode);
    final rawItems = outbox[key];
    if (rawItems == null) return;
    final items = _readItems(rawItems);
    final index = items.indexWhere((item) => item['id'] == id);
    if (index < 0) return;
    final attempts = (items[index]['attempts'] as int? ?? 0) + 1;
    final exponent = min(attempts - 1, 10);
    final delaySeconds = min(30 * (1 << exponent), 6 * 60 * 60);
    items[index]['attempts'] = attempts;
    items[index]['nextAttemptAt'] =
        (now ?? DateTime.now().millisecondsSinceEpoch) + delaySeconds * 1000;
    outbox[key] = items;
    await _box.put(_pendingNotificationsKey, outbox);
  }

  Future<void> acknowledgeNotification({
    required String familyCode,
    required String id,
  }) async {
    final outbox = _readFamilyMap(_pendingNotificationsKey);
    final key = _scope(familyCode);
    final rawItems = outbox[key];
    if (rawItems == null) return;
    final items = _readItems(rawItems)
      ..removeWhere((item) => item['id'] == id);
    if (items.isEmpty) {
      outbox.remove(key);
    } else {
      outbox[key] = items;
    }
    await _writeFamilyMap(_pendingNotificationsKey, outbox);
  }

  Future<void> clear() async {
    await _box.delete(_snapshotKey);
    await _box.delete(_pendingSnapshotsKey);
    await _box.delete(_pendingNotificationsKey);
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove(legacyCacheKey);
  }

  String _scope(String familyCode) => familyCode.trim().toUpperCase();

  String _newId(String prefix) {
    _idSequence++;
    return '$prefix-${DateTime.now().microsecondsSinceEpoch}-$_idSequence-${_random.nextInt(1 << 31)}';
  }

  Map<String, dynamic> _readFamilyMap(String key) {
    final raw = _box.get(key);
    if (raw == null) return {};
    if (raw is! Map) {
      throw const FormatException('La cola offline local no es válida.');
    }
    return Map<String, dynamic>.from(raw);
  }

  List<Map<String, dynamic>> _readItems(dynamic raw) {
    if (raw is! List || raw.any((item) => item is! Map)) {
      throw const FormatException('La cola de notificaciones local no es válida.');
    }
    return raw.map((item) => Map<String, dynamic>.from(item as Map)).toList();
  }

  Future<void> _writeFamilyMap(String key, Map<String, dynamic> map) async {
    if (map.isEmpty) {
      await _box.delete(key);
    } else {
      await _box.put(key, map);
    }
  }
}
