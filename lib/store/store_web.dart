import 'dart:js_interop';

import 'package:web/web.dart';

// Cache Storage instead of localStorage: the catalog (~5 MB) exceeds localStorage quotas.
const _cache = 'cochelinea';

Future<String?> readCache(String name) async {
  try {
    final cache = await window.caches.open(_cache).toDart;
    final res = await cache.match('$name.json'.toJS).toDart;
    return res == null ? null : (await res.text().toDart).toDart;
  } catch (_) {
    return null;
  }
}

Future<void> writeCache(String name, String data) async {
  final cache = await window.caches.open(_cache).toDart;
  await cache.put('$name.json'.toJS, Response(data.toJS)).toDart;
}
