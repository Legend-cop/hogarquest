import 'dart:convert';
import 'dart:io';

Future<void> main() async {
  final webDirectory = Directory('build/web');
  if (!await webDirectory.exists()) {
    throw StateError('No existe build/web; compila la aplicación web primero.');
  }

  const runtimeCanvasKitAssets = {
    'canvaskit/canvaskit.js',
    'canvaskit/canvaskit.wasm',
    'canvaskit/chromium/canvaskit.js',
    'canvaskit/chromium/canvaskit.wasm',
  };
  final assets = <String>[];
  await for (final entity in webDirectory.list(recursive: true)) {
    if (entity is! File) continue;
    var relativePath = entity.path.substring(webDirectory.path.length + 1);
    relativePath = relativePath.replaceAll('\\', '/');
    if (relativePath == 'flutter_service_worker.js' ||
        relativePath == '.last_build_id' ||
        relativePath.endsWith('.map') ||
        relativePath.endsWith('.symbols') ||
        (relativePath.startsWith('canvaskit/') &&
            !runtimeCanvasKitAssets.contains(relativePath))) {
      continue;
    }
    assets.add(relativePath);
  }
  assets.sort();

  final cacheId = DateTime.now().microsecondsSinceEpoch;
  final worker =
      '''
'use strict';

const CACHE_PREFIX = 'hogarquest-app-';
const CACHE_NAME = CACHE_PREFIX + '$cacheId';
const APP_ASSETS = ${jsonEncode(assets)};
const APP_SCOPE = self.registration.scope;

self.addEventListener('install', (event) => {
  event.waitUntil((async () => {
    const cache = await caches.open(CACHE_NAME);
    await cache.addAll(APP_ASSETS.map((asset) =>
      new Request(new URL(asset, APP_SCOPE), { cache: 'reload' })
    ));
    await self.skipWaiting();
  })());
});

self.addEventListener('activate', (event) => {
  event.waitUntil((async () => {
    const cacheNames = await caches.keys();
    await Promise.all(cacheNames
      .filter((name) => name.startsWith(CACHE_PREFIX) && name !== CACHE_NAME)
      .map((name) => caches.delete(name)));
    await self.clients.claim();
  })());
});

self.addEventListener('fetch', (event) => {
  const request = event.request;
  const url = new URL(request.url);
  const apiPath = new URL('api/', APP_SCOPE).pathname;
  const isApiRequest = url.pathname === '/api' ||
    url.pathname.startsWith('/api/') ||
    url.pathname.startsWith(apiPath);

  if (request.method !== 'GET' ||
      url.origin !== self.location.origin ||
      isApiRequest ||
      request.headers.has('authorization')) {
    return;
  }

  event.respondWith((async () => {
    const cache = await caches.open(CACHE_NAME);
    const cached = await cache.match(request, { ignoreSearch: true });
    if (cached) return cached;

    try {
      return await fetch(request);
    } catch (error) {
      if (request.mode === 'navigate') {
        const appShell = await cache.match(new URL('index.html', APP_SCOPE));
        if (appShell) return appShell;
      }
      throw error;
    }
  })());
});
''';

  final workerFile = File(
    '${webDirectory.path}${Platform.pathSeparator}flutter_service_worker.js',
  );
  await workerFile.writeAsString(worker);
  stdout.writeln('Generated offline worker for ${assets.length} web assets.');
}
