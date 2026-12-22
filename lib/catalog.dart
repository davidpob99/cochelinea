import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'buscyl.dart';
import 'store/store.dart';

const _versionKeys = [
  'iNumeroVersionLinea',
  'iNumeroVersionTrayecto',
  'iNumeroVersionVialesTrayecto',
  'iNumeroVersionParada',
  'iNumeroVersionParadaTrayecto',
];
const _format = 1;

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

String? _str(dynamic v) => v is String && v.trim().isNotEmpty ? v.trim() : null;

/// Buscyl's catalog (operators, lines, routes, stops), cached locally and refreshed
/// when topology/version/ changes. Records keep the same keys the old REST API used.
class Catalog {
  final List<Map> operators, lines, stops;
  final Map<String, Map> lineById = {}, routeById = {}, stopById = {};
  final Map<String, List<Map>> routesByLine = {};
  final Map<String, List<String>> stopsByRoute = {};
  final Map<String, Set<String>> routesByStop = {}, linesByStop = {}, provincesByLine = {};
  final Map<String, String> foldedName = {};

  Catalog._(Map data)
    : operators = (data['operators'] as List).cast(),
      lines = (data['lines'] as List).cast(),
      stops = (data['stops'] as List).cast() {
    for (final l in lines) {
      lineById[l['id']] = l;
      foldedName[l['id']] = fold('${l['code']} ${l['name']}');
    }
    for (final s in stops) {
      stopById[s['id']] = s;
      foldedName[s['id']] = fold(s['name'] ?? '');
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
    (data['route_stops'] as Map).forEach((routeId, ids) {
      final stopIds = (ids as List).cast<String>();
      stopsByRoute[routeId] = stopIds;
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

  static Future<Catalog>? _loading;

  /// True while the first download is running (no copy on disk yet).
  static final downloading = ValueNotifier(false);

  static Future<Catalog> load() => _loading ??= _start().catchError((Object e) {
    _loading = null;
    downloading.value = false;
    throw e;
  });

  static Future<Catalog> _start() async {
    final cached = await readCatalog();
    downloading.value = cached == null;
    // compute runs in an isolate on mobile and inline on web.
    final (catalog, fresh) = await compute(_loadIn, cached);
    if (fresh != null) await writeCatalog(fresh);
    downloading.value = false;
    return catalog;
  }

  /// Returns the catalog and, when it was downloaded again, its JSON to store.
  static Future<(Catalog, String?)> _loadIn(String? cachedRaw) async {
    Map? cached;
    try {
      cached = cachedRaw == null ? null : jsonDecode(cachedRaw);
      if (cached?['format'] != _format) cached = null;
    } catch (_) {}

    String version;
    try {
      final v = await Buscyl.version();
      version = jsonEncode([for (final k in _versionKeys) v[k]]);
    } catch (_) {
      if (cached != null) return (Catalog._(cached), null);
      rethrow;
    }
    if (cached != null && cached['version'] == version) return (Catalog._(cached), null);

    try {
      final data = await _download();
      data['version'] = version;
      data['format'] = _format;
      return (Catalog._(data), jsonEncode(data));
    } catch (_) {
      if (cached != null) return (Catalog._(cached), null);
      rethrow;
    }
  }

  static Future<Map<String, dynamic>> _download() async {
    final r = await (Buscyl.operators(), Buscyl.lines(), Buscyl.routes(), Buscyl.stops(), Buscyl.routeStops()).wait;
    final seqs = <String, List<(int, String)>>{};
    for (final rs in r.$5) {
      seqs.putIfAbsent(rs['iIdTrayecto'], () => []).add(((rs['iOrdenEnTrayecto'] as num).toInt(), rs['iIdParada']));
    }
    return {
      'operators': [
        for (final o in r.$1)
          {'id': (o['iIdOperator'] as String).trim(), 'name': _str(o['sName']), 'company': _str(o['sOperator'])},
      ],
      'lines': [
        for (final l in r.$2)
          {
            'id': l['iIdLinea'],
            'code': l['sCodigoPublico'],
            'name': l['sDenominacion'],
            'color': l['iColor'] == null
                ? null
                : ((l['iColor'] as int) & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase(),
            'operator_id': _str(l['iIdFlota']),
            'type': l['sLineType'],
          },
      ],
      'routes': [
        for (final t in r.$3)
          {
            'id': t['iIdLineaTrayecto'],
            'line_id': t['iIdLinea'],
            'public_id': t['sIdPublico'],
            'name': (t['sDenominacion'] ?? '').trim(),
            'headsign': t['sTextoPI'],
            'is_main': t['bPrincipal'] == true,
          },
      ],
      'stops': [
        for (final s in r.$4)
          if (s['dLat'] != null && s['dLong'] != null)
            {
              'id': s['iIdParada'],
              'code': s['sIdParada'],
              'name': s['sDenominacion'],
              'lat': s['dLat'],
              'lon': s['dLong'],
              'province_id': s['iIdProvince'],
            },
      ],
      'route_stops': {
        for (final e in seqs.entries) e.key: [for (final p in e.value..sort((a, b) => a.$1 - b.$1)) p.$2],
      },
    };
  }

  // --- Queries -------------------------------------------------------------

  List<Map> queryLines({String? q, String? stopId, String? provinceId}) {
    final fq = q == null ? null : fold(q);
    final byStop = stopId == null ? null : linesByStop[stopId] ?? const {};
    return [
      for (final l in lines)
        if ((fq == null || foldedName[l['id']]!.contains(fq)) &&
            (byStop == null || byStop.contains(l['id'])) &&
            (provinceId == null || (provincesByLine[l['id']]?.contains(provinceId) ?? false)))
          l,
    ]..sort((a, b) => (a['code'] ?? '').compareTo(b['code'] ?? ''));
  }

  List<Map> searchStops(String q, int limit) {
    final fq = fold(q);
    return ([
      for (final s in stops)
        if (s['code'] == q || foldedName[s['id']]!.contains(fq)) s,
    ]..sort((a, b) => (a['name'] ?? '').compareTo(b['name'] ?? ''))).take(limit).toList();
  }

  List<Map> stopsInBox(double minLon, double minLat, double maxLon, double maxLat, int limit) => [
    for (final s in stops)
      if (s['lat'] >= minLat && s['lat'] <= maxLat && s['lon'] >= minLon && s['lon'] <= maxLon) s,
  ].take(limit).toList();
}
