import 'dart:convert';
import 'dart:math';
import 'dart:ui';

import '../buscyl.dart';
import '../catalog.dart';
import '../models.dart';
import 'gtfs_schedule.dart';
import 'gtfs_source.dart';
import 'source.dart';

const _versionKeys = [
  'iNumeroVersionLinea',
  'iNumeroVersionTrayecto',
  'iNumeroVersionVialesTrayecto',
  'iNumeroVersionParada',
  'iNumeroVersionParadaTrayecto',
];

/// Metropolitan and regional buses of Castilla y León.
class BuscylSource implements TransitSource {
  @override
  String get id => 'buscyl';
  @override
  String get name => 'Buscyl';
  @override
  TransportMode get mode => TransportMode.bus;
  @override
  Color get color => const Color(0xFF4B0D1A); // CyL maroon

  // The name predates other sources; kept so existing installs reuse their copy.
  static final _cache = CatalogCache('catalog', format: 2, version: _version, download: _download, parse: Catalog.new);

  @override
  Future<Catalog> catalog() => _cache.load();

  // Buscyl only gives timetables by route and day: tool/build_buscyl.dart collects them.
  static final _timetable = CatalogCache(
    'buscyl_timetable',
    format: 1,
    version: () async => (await getJson('$dataBase/buscyl/version.json'))['version'],
    download: () async => await getJson('$dataBase/buscyl/data.json', timeout: const Duration(seconds: 90)),
    parse: (data) => GtfsSchedule(data['schedule']),
  );

  @override
  Future<GtfsSchedule> timetable() => _timetable.load();

  @override
  Future<List<Place>> placesInBox(double minLon, double minLat, double maxLon, double maxLat) async => [
    for (final s in (await catalog()).stopsInBox(minLon, minLat, maxLon, maxLat, 500)) Stop(s),
  ];

  final _shapes = <String, Future<List<List<double>>?>>{};

  @override
  Future<List<List<double>>?> routeShape(String routeId) => memoize(_shapes, routeId, () async {
    final coords = [
      for (final c in await Buscyl.routeCoordinates(routeId))
        if (c['dLat'] != null && c['dLong'] != null) [(c['dLong'] as num).toDouble(), (c['dLat'] as num).toDouble()],
    ];
    return coords.isEmpty ? null : coords;
  });

  final _next = <String, (DateTime, List<Departure>)>{};

  /// Live estimations merged with today's schedule (trip ids differ between both APIs).
  @override
  Future<List<Departure>> departures(String stopId) async {
    final hit = _next[stopId];
    if (hit != null && DateTime.now().isBefore(hit.$1)) return hit.$2;
    final c = await catalog();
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

  // Asking Buscyl for every line and day would take too long: the collected timetable tells
  // the day, and Buscyl only has to confirm it.
  @override
  Future<List<LaterDeparture>> laterDepartures(String stopId, Set<String> shown) async {
    final (c, schedule) = await (catalog(), timetable()).wait;
    final now = DateTime.now();
    return schedule.laterDepartures(
      c,
      stopId,
      now,
      shown: shown,
      confirm: (call) => Schedule.confirm(c, stopId, call, now),
    );
  }

  @override
  Future<DayTrips> trips(String routeId, DateTime day) async => day.isAfter(_lastDay())
      ? const DayTrips([], published: false)
      : DayTrips(await Schedule.trips(await catalog(), routeId, day));

  /// Buscyl answers with an error to later days.
  static DateTime _lastDay() => nextDay(DateTime.now(), 30);

  // Not from [timetable], which can be days old and lacks some trips.
  @override
  Future<NextService?> nextService(List<String> routeIds, DateTime after, DateTime last) async {
    final c = await catalog(), limit = _lastDay();
    Future<List<Trip>> tripsOn(DateTime day) async => [
      for (final trips in await Future.wait([for (final id in routeIds) Schedule.trips(c, id, day)])) ...trips,
    ];
    return searchService(
      tripsOn,
      after,
      last.isAfter(limit) ? limit : last,
      // Each route is another request.
      daysAtOnce: max(1, 7 ~/ routeIds.length),
    );
  }

  @override
  Future<List<(Stop, DateTime)>> stopTimes(String routeId, Trip trip, DateTime day) async =>
      Schedule.stopTimes(await catalog(), routeId, trip, day);

  /// Only source for now: lines whose name ends in "(SUSP)".
  @override
  Future<List<Alert>> alerts() async => [
    for (final l in (await catalog()).lines.map(Line.new))
      if (l.suspended) Alert(title: l.name.replaceAll('(SUSP)', '').trim(), lineIds: {l.id}, suspended: true),
  ];
}

Trip _trip(Map j) => Trip(
  id: j['iIdExpedicion'],
  departure: DateTime.parse(j['dtHora']),
  arrival: j['dtHoraLlegada'] == null ? null : DateTime.parse(j['dtHoraLlegada']),
);

List<Trip> parseTrips(List json) =>
    [for (final j in json) _trip(j)]..sort((a, b) => a.departure.compareTo(b.departure));

/// The first day with trips after [after] and up to [last], asking for some days at a time.
Future<NextService?> searchService(
  Future<List<Trip>> Function(DateTime day) tripsOn,
  DateTime after,
  DateTime last, {
  int daysAtOnce = 7,
}) async {
  DateTime? until;
  for (var start = nextDay(after); !start.isAfter(last); start = nextDay(start, daysAtOnce)) {
    final asking = [
      for (var i = 0; i < daysAtOnce; i++)
        if (nextDay(start, i) case final day when !day.isAfter(last)) (day, tripsOn(day)..ignore()),
    ];
    // In order: a failure only matters if no earlier day has service.
    for (final (day, asked) in asking) {
      final trips = await asked;
      until = day;
      if (trips.isNotEmpty) return NextService(found: (day, earliest(trips)), until: day);
    }
  }
  return until == null ? null : NextService(until: until);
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

  static String _today() {
    final date = isoDate(DateTime.now());
    if (date != _date) {
      _date = date;
      _trips.clear();
      _patterns.clear();
    }
    return date;
  }

  static String? _operatorOf(Catalog c, String routeId) => c.lineById[c.routeById[routeId]?['line_id']]?['operator_id'];

  static Future<List> _tripsOn(String operatorId, String routeId, String date) =>
      memoize(_trips, '$date|$routeId', () => Buscyl.trips(operatorId, routeId, date));

  /// All trips of a route on [day], by departure time.
  static Future<List<Trip>> trips(Catalog c, String routeId, DateTime day) async {
    final operatorId = _operatorOf(c, routeId);
    if (operatorId == null) return const [];
    _today();
    return parseTrips(await _tripsOn(operatorId, routeId, isoDate(day)));
  }

  /// Passing time at each stop of [trip], in order.
  static Future<List<(Stop, DateTime)>> stopTimes(Catalog c, String routeId, Trip trip, DateTime day) async {
    final operatorId = _operatorOf(c, routeId);
    if (operatorId == null) return const [];
    final offsets = await memoize(_patterns, trip.id, () => _offsets(operatorId, trip, isoDate(day)));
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
          : await memoize(_patterns, t['iIdPlantilla'], () => _offsets(operatorId, _trip(t), date));
      if (offsets.isEmpty || (arr != null && offsets.last.$2 != arr.difference(dep))) {
        offsets = await memoize(_patterns, t['iIdExpedicion'], () => _offsets(operatorId, _trip(t), date));
      }
      for (final (stop, offset) in offsets) {
        final time = dep.add(offset);
        if (stop == stopId && !time.isBefore(since)) out.add(Departure.ofRoute(c, routeId, time));
      }
    }
    return out;
  }

  /// Time of [call] according to Buscyl now, or null if the route no longer runs that day.
  static Future<DateTime?> confirm(Catalog c, String stopId, StopCall call, DateTime now) async {
    try {
      final found = await trips(c, call.routeId, DateTime.parse(call.date));
      if (found.isEmpty) return null;
      if (found.any((t) => t.departure.isAtSameMomentAs(call.start))) return call.time;
      // Its times have changed.
      final calls = await _routeDepartures(c, call.routeId, stopId, call.date, now);
      return calls.isEmpty ? null : calls.map((d) => d.time).reduce((a, b) => a.isBefore(b) ? a : b);
    } catch (_) {
      return call.time; // The collected timetable is still useful.
    }
  }

  static Future<List<(String, Duration)>> _offsets(String operatorId, Trip trip, String date) async {
    final times = await Buscyl.passingTimes(operatorId, trip.id, date);
    times.sort((a, b) => (a['iOrden'] as num).compareTo(b['iOrden'] as num));
    return [for (final p in times) (p['iIdParada'] as String, DateTime.parse(p['dtHora']).difference(trip.departure))];
  }
}

String? _str(dynamic v) => v is String && v.trim().isNotEmpty ? v.trim() : null;

/// An operator as the catalog stores it.
Map<String, dynamic> operatorJson(Map o) {
  final url = _str(o['sUrl']), booking = _str(o['sAdvanceBookingUrl']);
  String? page(String? url) => url?.replaceFirst(RegExp(r'/+$'), '');
  return {
    'id': (o['iIdOperator'] as String).trim(),
    'name': _str(o['sName']),
    'company': _str(o['sOperator'])?.replaceAll(RegExp(r'\s+'), ' '),
    'group': _str(o['sBusinessGroup']),
    'phone': _str(o['sPhone']),
    'url': url,
    // Often just the website again.
    'booking_url': page(booking) == page(url) ? null : booking,
  };
}

Future<String> _version() async {
  final v = await Buscyl.version();
  return jsonEncode([for (final k in _versionKeys) v[k]]);
}

Future<Map<String, dynamic>> _download() async {
  final r = await (Buscyl.operators(), Buscyl.lines(), Buscyl.routes(), Buscyl.stops(), Buscyl.routeStops()).wait;
  final seqs = <String, List<(int, String)>>{};
  for (final rs in r.$5) {
    seqs.putIfAbsent(rs['iIdTrayecto'], () => []).add(((rs['iOrdenEnTrayecto'] as num).toInt(), rs['iIdParada']));
  }
  return {
    'operators': [for (final o in r.$1) operatorJson(o)],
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
