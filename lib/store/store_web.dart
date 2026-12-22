import 'dart:js_interop';

import 'package:web/web.dart';

// Cache Storage instead of localStorage: the catalog (~5 MB) exceeds localStorage quotas.
const _cache = 'cochelinea';
const _key = 'catalog.json';

Future<String?> readCatalog() async {
  try {
    final cache = await window.caches.open(_cache).toDart;
    final res = await cache.match(_key.toJS).toDart;
    return res == null ? null : (await res.text().toDart).toDart;
  } catch (_) {
    return null;
  }
}

Future<void> writeCatalog(String data) async {
  final cache = await window.caches.open(_cache).toDart;
  await cache.put(_key.toJS, Response(data.toJS)).toDart;
}
