import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:hogarquest/db/local_database_cache.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory directory;
  late Box<dynamic> box;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    directory = await Directory.systemTemp.createTemp('hogarquest-cache-');
    Hive.init(directory.path);
    box = await Hive.openBox<dynamic>('test_cache');
  });

  tearDown(() async {
    await box.close();
    await Hive.close();
    await directory.delete(recursive: true);
  });

  test('stores and reloads a snapshot from Hive', () async {
    const snapshot = <String, dynamic>{
      'usuarios': [
        {'id': 5, 'nombre': 'Ada'},
      ],
      'deleted': [],
    };
    final cache = LocalDatabaseCache(box);

    await cache.save(snapshot);
    await box.close();
    box = await Hive.openBox<dynamic>('test_cache');

    expect(await LocalDatabaseCache(box).load(), snapshot);
  });

  test('migrates the SharedPreferences snapshot to Hive', () async {
    const snapshot = <String, dynamic>{
      'usuarios': [
        {'id': 8, 'nombre': 'Leo'},
      ],
    };
    SharedPreferences.setMockInitialValues({
      LocalDatabaseCache.legacyCacheKey: jsonEncode(snapshot),
    });

    expect(await LocalDatabaseCache(box).load(), snapshot);
    expect(
      (await SharedPreferences.getInstance()).getString(
        LocalDatabaseCache.legacyCacheKey,
      ),
      isNull,
    );

    await box.close();
    box = await Hive.openBox<dynamic>('test_cache');
    expect(await LocalDatabaseCache(box).load(), snapshot);
  });

  test('clears both current and legacy snapshots', () async {
    final cache = LocalDatabaseCache(box);
    await cache.save(const {'usuarios': []});
    SharedPreferences.setMockInitialValues({
      LocalDatabaseCache.legacyCacheKey: '{"usuarios":[]}',
    });

    await cache.clear();

    expect(await cache.load(), isNull);
    expect(
      (await SharedPreferences.getInstance()).getString(
        LocalDatabaseCache.legacyCacheKey,
      ),
      isNull,
    );
  });

  test('keeps only the latest pending snapshot for each family', () async {
    final cache = LocalDatabaseCache(box);
    final firstId = await cache.queueSnapshot(
      familyCode: 'ABC234',
      snapshot: const {'usuarios': []},
    );
    final secondId = await cache.queueSnapshot(
      familyCode: 'ABC234',
      snapshot: const {
        'usuarios': [
          {'id': 5},
        ],
      },
    );
    await cache.queueSnapshot(
      familyCode: 'XYZ789',
      snapshot: const {'usuarios': []},
    );

    await cache.acknowledgeSnapshot(familyCode: 'ABC234', id: firstId);

    final pending = await cache.pendingSnapshot(familyCode: 'ABC234');
    expect(pending?['id'], secondId);
    expect(pending?['snapshot'], {
      'usuarios': [
        {'id': 5},
      ],
    });
    expect(
      await cache.pendingSnapshot(familyCode: 'XYZ789'),
      isNotNull,
    );
  });

  test('retries queued notifications and acknowledges them by id', () async {
    final cache = LocalDatabaseCache(box);
    final id = await cache.enqueueNotification(
      familyCode: 'ABC234',
      userId: 5,
      title: 'Tarea completada',
      body: 'Nina completó Ordenar',
      data: const {'type': 'assignment', 'id': '12'},
    );

    expect(
      await cache.pendingNotifications(familyCode: 'ABC234', now: 1000),
      hasLength(1),
    );
    await cache.markNotificationAttempt(
      familyCode: 'ABC234',
      id: id,
      now: 1000,
    );
    expect(
      await cache.pendingNotifications(familyCode: 'ABC234', now: 1000),
      isEmpty,
    );

    await box.close();
    box = await Hive.openBox<dynamic>('test_cache');
    expect(
      await LocalDatabaseCache(box).pendingNotifications(
        familyCode: 'ABC234',
        now: 31000,
      ),
      hasLength(1),
    );

    await LocalDatabaseCache(box).acknowledgeNotification(
      familyCode: 'ABC234',
      id: id,
    );
    expect(
      await LocalDatabaseCache(box).pendingNotifications(
        familyCode: 'ABC234',
        now: 31000,
      ),
      isEmpty,
    );
  });
}
