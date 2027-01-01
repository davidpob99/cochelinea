import 'catalog.dart';
import 'directions.dart';
import 'models.dart';
import 'sources/source.dart';

export 'models.dart';

typedef LineAlert = ({Alert alert, List<Line> lines});

/// What the screens use: merges every source, or asks the one that owns an id.
class Api {
  /// Joins the sources' results; fails only if all of them do.
  static Future<List<T>> _merge<S extends DataSource, T>(Iterable<S> sources, Future<List<T>> Function(S) fetch) async {
    (Object, StackTrace)? error;
    var failed = 0;
    final results = await Future.wait([
      for (final s in sources)
        fetch(s).catchError((Object e, StackTrace st) {
          failed++;
          error ??= (e, st);
          return <T>[];
        }),
    ]);
    if (error case (final e, final st) when failed == results.length) Error.throwWithStackTrace(e, st);
    return [for (final r in results) ...r];
  }

  /// Starts loading the catalogs in the background.
  static void preload() {
    for (final s in Sources.transit) {
      s.catalog().ignore();
    }
  }

  static Future<List<Operator>> operators() =>
      _merge(Sources.transit, (s) async => [for (final o in (await s.catalog()).operators) Operator(o)]);

  /// The company that runs a line, if known.
  static Future<Operator?> operatorOf(Line line) async {
    final catalog = await Sources.of(line.id).catalog();
    final found = catalog.operators.where((o) => o['id'] == line.operatorId).firstOrNull;
    return found == null ? null : Operator(found);
  }

  static Future<List<Place>> placesInBox(double minLon, double minLat, double maxLon, double maxLat) =>
      _merge(Sources.all, (s) => s.placesInBox(minLon, minLat, maxLon, maxLat));

  /// Stops and bike stations by name or number.
  static Future<List<Place>> searchPlaces(String q) async {
    final places = await _merge(
      Sources.all,
      (s) async => <Place>[
        ...switch (s) {
          TransitSource() => [for (final j in (await s.catalog()).searchStops(q, 20)) Stop(j)],
          StationSource() => (await s.searchStations(q)).take(20),
          _ => const [],
        },
      ],
    );
    return places..sort((a, b) => a.name.compareTo(b.name));
  }

  /// A bike station as it is now.
  static Future<BikeStation> station(String id) async => switch (Sources.owner(id)) {
    final StationSource s => (await s.stations()).firstWhere((s) => s.id == id),
    _ => throw ArgumentError.value(id, 'id', 'not a bike station'),
  };

  static Future<List<Line>> lines({String? provinceId, String? stopId, String? q}) async {
    final lines = await _merge(
      stopId == null ? Sources.transit : [Sources.of(stopId)],
      (s) async => [
        for (final l in (await s.catalog()).queryLines(q: q, stopId: stopId, provinceId: provinceId)) Line(l),
      ],
    );
    return lines..sort((a, b) => compareCodes(a.code, b.code));
  }

  /// The directions of a line. Only Buscyl has a route for each variant of the way: in the
  /// other networks each route is a direction.
  static Future<List<Direction>> directions(String lineId) async {
    final source = Sources.of(lineId);
    final c = await source.catalog();
    final routes = c.routesByLine[lineId] ?? const <Map>[];
    final groups = source.id == 'buscyl'
        ? groupRoutes(routes, stopsByRoute: c.stopsByRoute, stopById: c.stopById)
        : [
            for (final r in routes) [r],
          ];
    final names = directionNames(c.lineById[lineId]?['name'] ?? '', groups);
    return [
      for (final (i, group) in groups.indexed)
        Direction(names[i], [for (final r in group) BusRoute(r, stopCount: c.stopsByRoute[r['id']]?.length)]),
    ];
  }

  static Future<List<Stop>> routeStops(String routeId) async {
    final c = await Sources.of(routeId).catalog();
    return [
      for (final id in c.stopsByRoute[routeId] ?? const <String>[])
        if (c.stopById[id] != null) Stop(c.stopById[id]!),
    ];
  }

  /// [lon, lat] pairs, or null if no shape.
  static Future<List<List<double>>?> routeShape(String routeId) => Sources.of(routeId).routeShape(routeId);

  static Future<List<Departure>> next(String stopId) => Sources.of(stopId).departures(stopId);

  /// The next departure, on a later day, of each line of a stop that has no more today.
  static Future<List<LaterDeparture>> laterDepartures(String stopId, Set<String> shown) async =>
      Sources.of(stopId).laterDepartures(stopId, shown);

  static Future<DayTrips> trips(String routeId, DateTime day) => Sources.of(routeId).trips(routeId, day);

  /// Fails if any of its routes does: the timetable would lack trips without saying so.
  static Future<DirectionTrips> directionTrips(Direction direction, DateTime day) async {
    final days = await Future.wait([for (final r in direction.routes) trips(r.id, day)]);
    return (
      published: days.any((d) => d.published),
      trips: [
        for (final (i, d) in days.indexed)
          for (final trip in d.trips) (direction.routes[i], trip),
      ]..sort((a, b) => a.$2.departure.compareTo(b.$2.departure)),
    );
  }

  /// The first day any route of [direction] runs after [after] and up to [last]; null if none
  /// of them has a timetable.
  static Future<NextService?> nextService(Direction direction, DateTime after, DateTime last) =>
      Sources.of(direction.routes.first.id).nextService([for (final r in direction.routes) r.id], after, last);

  static Future<List<(Stop, DateTime)>> stopTimes(String routeId, Trip trip, DateTime day) =>
      Sources.of(routeId).stopTimes(routeId, trip, day);

  /// Alerts in force with the lines they affect, optionally of one province.
  static Future<List<LineAlert>> alerts({String? provinceId}) async {
    final found = await _merge(Sources.transit, (s) async {
      final (c, alerts) = await (s.catalog(), s.alerts()).wait;
      return <LineAlert>[
        for (final a in alerts)
          if (provinceId == null || _affects(c, a, provinceId))
            (
              alert: a,
              lines: [
                for (final id in a.lineIds)
                  if (c.lineById[id] case final line?) Line(line),
              ]..sort((a, b) => compareCodes(a.code, b.code)),
            ),
      ];
    });
    String code(LineAlert a) => a.lines.firstOrNull?.code ?? '';
    return found..sort((a, b) => compareCodes(code(a), code(b)));
  }

  /// An alert without lines or stops is about the whole network.
  static bool _affects(Catalog c, Alert a, String provinceId) {
    if (a.lineIds.isNotEmpty) return a.lineIds.any((id) => c.provincesByLine[id]?.contains(provinceId) ?? false);
    if (a.stopIds.isNotEmpty) return a.stopIds.any((id) => c.stopById[id]?['province_id'] == provinceId);
    return c.provincesByLine.values.any((provinces) => provinces.contains(provinceId));
  }
}
