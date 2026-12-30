import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'store/store.dart';

String fold(String s) {
  const from = 'áàäâéèëêíìïîóòöôúùüûñç';
  const to = 'aaaaeeeeiiiioooouuuunc';
  final out = StringBuffer();
  for (final c in s.toLowerCase().split('')) {
    final i = from.indexOf(c);
    out.write(i < 0 ? c : to[i]);
  }
  return out.toString();
}

/// Index of a source's operators, lines, routes and stops.
class Catalog {
  final List<Map> operators, lines, stops;
  final Map<String, Map> lineById = {}, routeById = {}, stopById = {};
  final Map<String, List<Map>> routesByLine = {};
  final Map<String, List<String>> stopsByRoute = {};
  final Map<String, Set<String>> routesByStop = {}, linesByStop = {}, provincesByLine = {};
  // Apart: in a GTFS feed a line and a stop can have the same id.
  final Map<String, String> _foldedLine = {}, _foldedStop = {};

  Catalog(Map data)
    : operators = (data['operators'] as List).cast(),
      lines = (data['lines'] as List).cast(),
      stops = (data['stops'] as List).cast() {
    for (final l in lines) {
      lineById[l['id']] = l;
      _foldedLine[l['id']] = fold('${l['code']} ${l['name']}');
    }
    for (final s in stops) {
      stopById[s['id']] = s;
      _foldedStop[s['id']] = fold(s['name'] ?? '');
    }
    for (final Map r in data['routes']) {
      routeById[r['id']] = r;
      routesByLine.putIfAbsent(r['line_id'], () => []).add(r);
    }
    for (final rs in routesByLine.values) {
      rs.sort((a, b) {
        if (a['is_main'] != b['is_main']) return a['is_main'] ? -1 : 1;
        return (a['public_id'] ?? '').compareTo(b['public_id'] ?? '');
      });
    }
    (data['route_stops'] as Map).forEach((routeId, ids) => stopsByRoute[routeId] = (ids as List).cast());
    // Stops only some trips serve: not in the route's list, but the route calls there.
    final variants = (data['variant_stops'] as Map?) ?? const {};
    stopsByRoute.forEach((routeId, main) {
      final stopIds = [...main, ...?(variants[routeId] as List?)?.cast<String>()];
      final lineId = routeById[routeId]?['line_id'];
      for (final sid in stopIds) {
        routesByStop.putIfAbsent(sid, () => {}).add(routeId);
        if (lineId == null) continue;
        linesByStop.putIfAbsent(sid, () => {}).add(lineId);
        final province = stopById[sid]?['province_id'];
        if (province != null) provincesByLine.putIfAbsent(lineId, () => {}).add(province);
      }
    });
  }

  // --- Queries -------------------------------------------------------------

  List<Map> queryLines({String? q, String? stopId, String? provinceId}) {
    final fq = q == null ? null : fold(q);
    final byStop = stopId == null ? null : linesByStop[stopId] ?? const {};
    return [
      for (final l in lines)
        if ((fq == null || _foldedLine[l['id']]!.contains(fq)) &&
            (byStop == null || byStop.contains(l['id'])) &&
            (provinceId == null || (provincesByLine[l['id']]?.contains(provinceId) ?? false)))
          l,
    ];
  }

  List<Map> searchStops(String q, int limit) {
    final fq = fold(q);
    return ([
      for (final s in stops)
        if (s['code'] == q || _foldedStop[s['id']]!.contains(fq)) s,
    ]..sort((a, b) => (a['name'] ?? '').compareTo(b['name'] ?? ''))).take(limit).toList();
  }

  List<Map> stopsInBox(double minLon, double minLat, double maxLon, double maxLat, int limit) => [
    for (final s in stops)
      if (s['lat'] >= minLat && s['lat'] <= maxLat && s['lon'] >= minLon && s['lon'] <= maxLon) s,
  ].take(limit).toList();
}

typedef _Job<T> = ({
  String? cached,
  int format,
  Future<String> Function() version,
  Future<Map<String, dynamic>> Function() download,
  T Function(Map) parse,
});

/// A source's catalog or timetable, stored locally and downloaded again when its version changes.
class CatalogCache<T extends Object> {
  /// File name in the local store.
  final String name;
  final int format;

  /// These run in an isolate: they can only capture what can be sent to it. If the data
  /// carries its own version, that one is stored.
  final Future<String> Function() version;
  final Future<Map<String, dynamic>> Function() download;
  final T Function(Map) parse;

  CatalogCache(this.name, {required this.format, required this.version, required this.download, required this.parse});

  /// True while any first download is running (no copy on disk yet).
  static final downloading = ValueNotifier(false);
  static final _firstDownloads = <String>{};

  void _setDownloading(bool on) {
    on ? _firstDownloads.add(name) : _firstDownloads.remove(name);
    downloading.value = _firstDownloads.isNotEmpty;
  }

  Future<T>? _loading;

  Future<T> load() => _loading ??= _start().catchError((Object e) {
    _loading = null;
    _setDownloading(false);
    throw e;
  });

  Future<T> _start() async {
    final cached = await readCache(name);
    _setDownloading(cached == null);
    // compute runs in an isolate on mobile and inline on web.
    final (catalog, fresh) = await compute(_loadIn<T>, (
      cached: cached,
      format: format,
      version: version,
      download: download,
      parse: parse,
    ));
    if (fresh != null) await writeCache(name, fresh);
    _setDownloading(false);
    return catalog;
  }

  /// Returns the catalog and, when it was downloaded again, its JSON to store.
  static Future<(T, String?)> _loadIn<T extends Object>(_Job<T> job) async {
    Map? cached;
    try {
      cached = job.cached == null ? null : jsonDecode(job.cached!);
      if (cached?['format'] != job.format) cached = null;
    } catch (_) {}

    try {
      final version = await job.version();
      if (cached != null && cached['version'] == version) return (job.parse(cached), null);
      final data = await job.download();
      data['version'] ??= version;
      data['format'] = job.format;
      return (job.parse(data), jsonEncode(data));
    } catch (_) {
      if (cached != null) return (job.parse(cached), null);
      rethrow;
    }
  }
}
