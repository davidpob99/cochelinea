import 'dart:math';

import 'text.dart';

/// Stops this close are the same place: each side of the street has its own.
const _near = 300.0;

/// Share of the pairs of common stops, above the ones that say the opposite, needed to decide.
const _agreement = 0.6;

/// Groups the routes of a line that go the same way, each group with its main route first.
///
/// Buscyl does not tell the direction: it comes from the order of the stops. A route stays
/// alone if it is not clear, since a wrong direction is worse than one more to choose.
/// [routes] are the ones of a catalog, in its order.
List<List<Map>> groupRoutes(
  List<Map> routes, {
  required Map<String, List<String>> stopsByRoute,
  required Map<String, Map> stopById,
}) {
  if (routes.length < 2) {
    return [
      for (final r in routes) [r],
    ];
  }
  final ways = {
    for (final r in routes)
      r: [
        for (final id in stopsByRoute[r['id']] ?? const <String>[])
          if (stopById[id] case final stop?) ((stop['lat'] as num).toDouble(), (stop['lon'] as num).toDouble()),
      ],
  };
  final known = <(Map, Map), int>{};
  int compare(Map a, Map b) => known[(a, b)] ??= known[(b, a)] ??= _compare(ways[a]!, ways[b]!);

  // The first two that go opposite ways, or just the first one.
  Map? opposite(Map route) => routes.where((r) => r != route && compare(route, r) < 0).firstOrNull;
  final first = routes.firstWhere((r) => opposite(r) != null, orElse: () => routes.first);
  final there = [first], back = [?opposite(first)];

  final pending = [
    for (final r in routes)
      if (!there.contains(r) && !back.contains(r)) r,
  ];
  // A route can be unclear until another one that is like it has been placed.
  for (var placed = true; placed;) {
    placed = false;
    for (final r in [...pending]) {
      // Two main routes are usually the two directions, even if their stops say otherwise.
      if (back.isEmpty && r['is_main'] == true && first['is_main'] == true) continue;
      final signs = {for (final o in there) compare(r, o), for (final o in back) -compare(r, o)}..remove(0);
      if (signs.length != 1) continue;
      final (own, other) = signs.single > 0 ? (there, back) : (back, there);
      if (_headsign(r) case final headsign?
          when !_isOrigin(headsign, r) &&
              other.isNotEmpty &&
              headsign == _headsign(other.first) &&
              headsign != _headsign(own.first)) {
        continue;
      }
      own.add(r);
      pending.remove(r);
      placed = true;
    }
  }
  int order(Map a, Map b) => routes.indexOf(a) - routes.indexOf(b);
  return [
    there..sort(order),
    if (back.isNotEmpty) back..sort(order),
    // The others can still go the same way as each other.
    ...groupRoutes(pending, stopsByRoute: stopsByRoute, stopById: stopById),
  ];
}

/// The name of each group of routes of a line: where it goes, if that tells them apart, or the
/// name of a route. It comes from the route that goes as far as the name of the line says, or
/// else from the main one. A line without variants keeps the names of its routes.
List<String> directionNames(String lineName, List<List<Map>> groups) {
  String name(Map route) => ((route['name'] ?? route['headsign'] ?? '') as String).trim();
  if (groups.every((g) => g.length == 1)) return [for (final g in groups) name(g.first)];

  final ends = _ends(lineName);
  bool isEnd(String? place) => place != null && ends.any((end) => _samePlace(place, end));
  bool goesToEnd(Map route, Map main) {
    final headsign = _headsign(route);
    if (!isEnd(headsign) || _isOrigin(headsign!, route)) return false;
    // Nor where the main one starts: the headsign or the stops of this one are wrong.
    final own = _ends(name(main));
    return own.length < 2 || !_samePlace(own.first, headsign);
  }

  for (final chosen in [
    [for (final g in groups) g.firstWhere((r) => goesToEnd(r, g.first), orElse: () => g.first)],
    [for (final g in groups) g.first],
  ]) {
    final headsigns = {for (final r in chosen) _headsign(r)};
    if (headsigns.length == groups.length && !headsigns.contains(null)) {
      return [for (final r in chosen) (r['headsign'] as String).trim()];
    }
  }
  bool isWhole(Map route) {
    final own = _ends(name(route));
    return ends.length == 2 &&
        own.length == 2 &&
        own.every(isEnd) &&
        ends.every((e) => own.any((o) => _samePlace(o, e)));
  }

  return [for (final g in groups) name(g.firstWhere(isWhole, orElse: () => g.first))];
}

/// First and last places of a name such as "LEON - SABERO, POR MODINO".
List<String> _ends(String name) {
  final places = [
    for (final place in fold(name).replaceAll(RegExp(r'\(.*?\)|,.*'), ' ').split(RegExp('[-–]')))
      if (place.trim().isNotEmpty) place.trim(),
  ];
  return places.length < 2 ? places : [places.first, places.last];
}

/// Whether one is the other with more words: "olmo" and "olmo de la guareña".
bool _samePlace(String a, String b) {
  String words(String s) => ' ${s.replaceAll(RegExp('[^a-z0-9]+'), ' ').trim()} ';
  final x = words(a), y = words(b);
  return x.trim().isNotEmpty && y.trim().isNotEmpty && (x.contains(y) || y.contains(x));
}

String? _headsign(Map route) {
  final headsign = fold(route['headsign'] ?? '').trim();
  return headsign.isEmpty ? null : headsign;
}

/// Whether a headsign is, by mistake, where the route starts according to its name.
bool _isOrigin(String headsign, Map route) {
  final places = fold(route['name'] ?? '').split('-');
  return places.length > 1 && places.first.contains(headsign) && !places.last.contains(headsign);
}

typedef _Point = (double, double);

/// Metres between two points, exact enough at this scale.
double _metres(_Point a, _Point b) {
  final y = a.$1 - b.$1, x = (a.$2 - b.$2) * cos(a.$1 * pi / 180);
  return 111320 * sqrt(x * x + y * y);
}

/// 1 if both go the same way, -1 if opposite ways and 0 if it is not clear, whatever the order
/// of [a] and [b].
int _compare(List<_Point> a, List<_Point> b) {
  final x = _compareOneWay(a, b), y = _compareOneWay(b, a);
  return x == y ? x : 0;
}

int _compareOneWay(List<_Point> a, List<_Point> b) {
  if (a.length < 2 || b.length < 2) return 0;
  // The position in b of each stop of a.
  final common = <int>[];
  for (final stop in a) {
    var best = 0, distance = double.infinity;
    for (final (i, other) in b.indexed) {
      final d = _metres(stop, other);
      if (d < distance) (best, distance) = (i, d);
    }
    if (distance <= _near) common.add(best);
  }
  var same = 0, opposite = 0;
  for (var i = 0; i < common.length; i++) {
    for (var j = 0; j < i; j++) {
      if (common[i] > common[j]) same++;
      if (common[i] < common[j]) opposite++;
    }
  }
  if (same + opposite > 0) {
    final balance = (same - opposite) / (same + opposite);
    return balance >= _agreement
        ? 1
        : balance <= -_agreement
        ? -1
        : 0;
  }
  // A single place in common tells nothing, not even the last stop of both: they can arrive
  // from opposite sides.
  return 0;
}
