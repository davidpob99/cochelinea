import 'package:material_ui/material_ui.dart';

import 'buscyl.dart';
import 'catalog.dart';

Color hexColor(String? hex, [Color fallback = const Color(0xFF1F4E9C)]) =>
    hex == null || hex.length != 6 ? fallback : Color(int.parse('FF$hex', radix: 16));

class Line {
  final String id, code, name;
  final String? operatorId;
  final Color color;
  final Map json;
  Line(this.json)
    : id = json['id'],
      code = json['code'] ?? '',
      name = json['name'] ?? '',
      operatorId = json['operator_id'],
      color = hexColor(json['color']);

  bool get suspended => name.contains('(SUSP)');
}

class Operator {
  final String id, name;
  Operator(Map j) : id = j['id'], name = j['company'] ?? j['name'] ?? j['id'];
}

class BusRoute {
  final String id, name;
  BusRoute(Map j) : id = j['id'], name = j['name'] ?? j['headsign'] ?? '';
}

class Stop {
  final String id, name;
  final String? code;
  final double lat, lon;
  Stop(Map j)
    : id = j['id'],
      name = j['name'] ?? '',
      code = j['code'],
      lat = (j['lat'] as num?)?.toDouble() ?? 0,
      lon = (j['lon'] as num?)?.toDouble() ?? 0;
}

class Departure {
  final String? routeId, lineId, lineCode, headsign;
  final DateTime time;
  final bool live;
  Departure({this.routeId, this.lineId, this.lineCode, this.headsign, required this.time, this.live = false});

  factory Departure.ofRoute(Catalog c, String? routeId, DateTime time, {bool live = false}) {
    final route = c.routeById[routeId];
    return Departure(
      routeId: routeId,
      lineId: route?['line_id'],
      lineCode: c.lineById[route?['line_id']]?['code'],
      headsign: route?['headsign'] ?? route?['name'],
      time: time,
      live: live,
    );
  }

  int get minutes => time.difference(DateTime.now()).inMinutes.clamp(0, 9999);

  String get label {
    if (minutes < 60) return '$minutes min';
    return hhmm(time);
  }
}

String _two(int n) => n.toString().padLeft(2, '0');

/// Local wall-clock time.
String hhmm(DateTime time) {
  final t = time.toLocal();
  return '${_two(t.hour)}:${_two(t.minute)}';
}

class Trip {
  final String id;
  final DateTime departure;
  final DateTime? arrival;
  Trip(Map j)
    : id = j['iIdExpedicion'],
      departure = DateTime.parse(j['dtHora']),
      arrival = j['dtHoraLlegada'] == null ? null : DateTime.parse(j['dtHoraLlegada']);

  static List<Trip> parse(List json) =>
      [for (final j in json) Trip(j)]..sort((a, b) => a.departure.compareTo(b.departure));
}

class Api {
  static Future<List<Operator>> operators() async => [for (final o in (await Catalog.load()).operators) Operator(o)];

  static Future<List<Stop>> stopsInBox(double minLon, double minLat, double maxLon, double maxLat) async => [
    for (final s in (await Catalog.load()).stopsInBox(minLon, minLat, maxLon, maxLat, 500)) Stop(s),
  ];

  static Future<List<Stop>> searchStops(String q) async => [
    for (final s in (await Catalog.load()).searchStops(q, 20)) Stop(s),
  ];

  static Future<List<Line>> lines({String? provinceId, String? stopId, String? q}) async => [
    for (final l in (await Catalog.load()).queryLines(q: q, stopId: stopId, provinceId: provinceId)) Line(l),
  ];

  static Future<List<BusRoute>> routes(String lineId) async => [
    for (final r in (await Catalog.load()).routesByLine[lineId] ?? const []) BusRoute(r),
  ];

  static Future<List<Stop>> routeStops(String routeId) async {
    final c = await Catalog.load();
    return [
      for (final id in c.stopsByRoute[routeId] ?? const <String>[])
        if (c.stopById[id] != null) Stop(c.stopById[id]!),
    ];
  }

  static final _shapes = <String, Future<List<List<double>>?>>{};

  /// [lon, lat] pairs, or null if no shape.
  static Future<List<List<double>>?> routeShape(String routeId) => _cached(_shapes, routeId, () async {
    final coords = [
      for (final c in await Buscyl.routeCoordinates(routeId))
        if (c['dLat'] != null && c['dLong'] != null) [(c['dLong'] as num).toDouble(), (c['dLat'] as num).toDouble()],
    ];
    return coords.isEmpty ? null : coords;
  });

  static final _next = <String, (DateTime, List<Departure>)>{};

  /// Live estimations merged with today's schedule (trip ids differ between both APIs).
  static Future<List<Departure>> next(String stopId) async {
    final hit = _next[stopId];
    if (hit != null && DateTime.now().isBefore(hit.$1)) return hit.$2;
    final c = await Catalog.load();
    final now = DateTime.now();
    final (estimations, scheduled) = await (
      Buscyl.estimations(stopId).catchError((_) => const []),
      Schedule.departures(c, stopId, since: now.subtract(lateness)),
    ).wait;
    // One vehicle can be reported once per trip it is assigned to.
    final seen = <String>{};
    final live = [
      for (final e in estimations)
        if (e['bReal'] == true &&
            seen.add('${c.routeById[e['iIdLineaTrayecto']]?['line_id']}|${e['dtHora']}|${e['iMetros']}'))
          Departure.ofRoute(c, e['iIdLineaTrayecto'], DateTime.parse(e['dtHora']), live: true),
    ];
    final result = [
      for (final d in mergeDepartures(live, scheduled))
        if (d.live || !d.time.isBefore(now)) d,
    ].take(20).toList();
    _next[stopId] = (DateTime.now().add(const Duration(seconds: 45)), result);
    return result;
  }
}

const lateness = Duration(minutes: 30), earliness = Duration(minutes: 5);

/// Each live departure replaces the closest scheduled one of its route, assuming
/// buses run at most [lateness] late or [earliness] early.
List<Departure> mergeDepartures(List<Departure> live, List<Departure> scheduled) {
  final remaining = [...scheduled];
  for (final l in live) {
    Departure? match;
    for (final s in remaining) {
      final delay = l.time.difference(s.time);
      if (s.routeId == l.routeId &&
          delay <= lateness &&
          -delay <= earliness &&
          (match == null || delay.abs() < l.time.difference(match.time).abs())) {
        match = s;
      }
    }
    remaining.remove(match);
  }
  return [...live, ...remaining]..sort((a, b) => a.time.compareTo(b.time));
}

/// Timetables, cached for the day. Departures at a stop are built from timetable/trips
/// plus one passing-times request per trip template (iIdPlantilla).
class Schedule {
  static String _date = '';
  static final _trips = <String, Future<List>>{};
  static final _patterns = <String, Future<List<(String, Duration)>>>{};

  static String _isoDate(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';

  static String _today() {
    final date = _isoDate(DateTime.now());
    if (date != _date) {
      _date = date;
      _trips.clear();
      _patterns.clear();
    }
    return date;
  }

  static String? _operatorOf(Catalog c, String routeId) => c.lineById[c.routeById[routeId]?['line_id']]?['operator_id'];

  static Future<List> _tripsOn(String operatorId, String routeId, String date) =>
      _cached(_trips, '$date|$routeId', () => Buscyl.trips(operatorId, routeId, date));

  /// All trips of a route on [day], by departure time.
  static Future<List<Trip>> trips(String routeId, DateTime day) async {
    final operatorId = _operatorOf(await Catalog.load(), routeId);
    if (operatorId == null) return const [];
    _today();
    return Trip.parse(await _tripsOn(operatorId, routeId, _isoDate(day)));
  }

  /// Passing time at each stop of [trip], in order.
  static Future<List<(Stop, DateTime)>> stopTimes(String routeId, Trip trip, DateTime day) async {
    final c = await Catalog.load();
    final operatorId = _operatorOf(c, routeId);
    if (operatorId == null) return const [];
    final offsets = await _cached(_patterns, trip.id, () => _offsets(operatorId, trip, _isoDate(day)));
    return [
      for (final (id, offset) in offsets)
        if (c.stopById[id] case final stop?) (Stop(stop), trip.departure.add(offset)),
    ];
  }

  /// Departures from [since] on, which may lie in the past.
  static Future<List<Departure>> departures(Catalog c, String stopId, {required DateTime since}) async {
    final date = _today();
    final found = <Departure>[];
    await Future.wait([
      for (final routeId in c.routesByStop[stopId] ?? const <String>{})
        _routeDepartures(c, routeId, stopId, date, since).then(found.addAll, onError: (_) {}),
    ]);
    return found..sort((a, b) => a.time.compareTo(b.time));
  }

  static Future<List<Departure>> _routeDepartures(
    Catalog c,
    String routeId,
    String stopId,
    String date,
    DateTime since,
  ) async {
    final operatorId = _operatorOf(c, routeId);
    if (operatorId == null) return const [];
    final trips = await _tripsOn(operatorId, routeId, date);
    final out = <Departure>[];
    for (final t in trips) {
      final dep = DateTime.parse(t['dtHora']);
      final arr = t['dtHoraLlegada'] == null ? null : DateTime.parse(t['dtHoraLlegada']);
      if ((arr ?? dep.add(const Duration(hours: 6))).isBefore(since)) continue;
      var offsets = t['iIdPlantilla'] == null
          ? const <(String, Duration)>[]
          : await _cached(_patterns, t['iIdPlantilla'], () => _offsets(operatorId, Trip(t), date));
      if (offsets.isEmpty || (arr != null && offsets.last.$2 != arr.difference(dep))) {
        offsets = await _cached(_patterns, t['iIdExpedicion'], () => _offsets(operatorId, Trip(t), date));
      }
      for (final (stop, offset) in offsets) {
        final time = dep.add(offset);
        if (stop == stopId && !time.isBefore(since)) out.add(Departure.ofRoute(c, routeId, time));
      }
    }
    return out;
  }

  static Future<List<(String, Duration)>> _offsets(String operatorId, Trip trip, String date) async {
    final times = await Buscyl.passingTimes(operatorId, trip.id, date);
    times.sort((a, b) => (a['iOrden'] as num).compareTo(b['iOrden'] as num));
    return [for (final p in times) (p['iIdParada'] as String, DateTime.parse(p['dtHora']).difference(trip.departure))];
  }
}

/// Memoizes [fetch] under [key]; a failed fetch is forgotten so the next call retries.
Future<T> _cached<T>(Map<String, Future<T>> cache, String key, Future<T> Function() fetch) => cache.putIfAbsent(
  key,
  () => fetch().catchError((Object e) {
    cache.remove(key);
    throw e;
  }),
);
