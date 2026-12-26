import 'package:flutter/foundation.dart';

import '../models.dart';
import '../sources/gtfs_schedule.dart';
import '../sources/source.dart';
import 'planner.dart';

/// What the search found, with what is needed to show it.
class Journeys {
  final List<Itinerary> itineraries;

  /// By route id and by stop id.
  final Map<String, Line> lines;
  final Map<String, Stop> stops;

  /// Bike stations as they are now, by id.
  final Map<String, BikeStation> stations;

  /// Sources left out: down, or without a timetable for that day.
  final List<String> missing;

  /// Whether there are stops to walk to at each end.
  final bool stopsNearFrom, stopsNearTo;
  const Journeys(
    this.itineraries, {
    this.lines = const {},
    this.stops = const {},
    this.stations = const {},
    this.missing = const [],
    this.stopsNearFrom = true,
    this.stopsNearTo = true,
  });
}

/// No source has a timetable for the day asked for.
class NoTimetable implements Exception {
  const NoTimetable();
}

typedef _Job = ({
  List<GtfsSchedule> schedules,
  Map<String, Point> points,
  Set<String> suspended,
  List<PlannerStation> stations,
  Point from,
  Point to,
  DateTime when,
});
typedef _Found = ({List<Itinerary> itineraries, bool nearFrom, bool nearTo});

_Found _search(_Job job) {
  final when = job.when;
  final network = Network(
    job.schedules,
    (id) => job.points[id],
    DateTime(when.year, when.month, when.day),
    suspendedRoutes: job.suspended,
  );
  return (
    itineraries: network.plan(job.from, job.to, when, stations: job.stations),
    nearFrom: network.hasStopsNear(job.from),
    nearTo: network.hasStopsNear(job.to),
  );
}

/// How long the bikes and docks of now can be relied on.
const bikesReliable = Duration(minutes: 30);

/// The bike stations; none if they cannot be loaded, since the buses are still useful.
Future<List<BikeStation>> _stations() async {
  final found = await Future.wait([
    for (final s in Sources.all.whereType<StationSource>())
      s.stations().catchError((Object e) {
        debugPrint('stations of ${s.name}: $e');
        return const <BikeStation>[];
      }),
  ]);
  return [for (final f in found) ...f];
}

/// Ways to go from a place to another with every source together, leaving at [when] (local
/// time) or later. Everything is worked out on the device. Without [bikes], only by bus and on foot.
Future<Journeys> planJourney(Point from, Point to, DateTime when, {bool bikes = true}) async {
  final day = isoDate(when);
  final loadingStations = bikes ? _stations() : Future.value(const <BikeStation>[]);
  final loaded = await Future.wait([
    for (final s in Sources.transit)
      () async {
        try {
          final (catalog, schedule) = await (s.catalog(), s.timetable()).wait;
          return (source: s, catalog: catalog, schedule: schedule);
        } catch (e) {
          debugPrint('timetable of ${s.name}: $e');
          return (source: s, catalog: null, schedule: null);
        }
      }(),
  ]);
  if (loaded.every((l) => l.schedule == null)) throw Exception('No timetable could be loaded');
  final usable = [
    for (final l in loaded)
      if (l.schedule?.days.containsKey(day) ?? false) l,
  ];
  if (usable.isEmpty) throw const NoTimetable();

  final stations = await loadingStations;
  // For later on, nobody knows: only leave out the stations that are not working.
  final soon = when.difference(DateTime.now()) < bikesReliable;

  final job = (
    schedules: [for (final l in usable) l.schedule!],
    points: <String, Point>{
      for (final l in usable)
        for (final s in l.catalog!.stops)
          if (s['lat'] != null && s['lon'] != null)
            s['id']: (lat: (s['lat'] as num).toDouble(), lon: (s['lon'] as num).toDouble()),
    },
    // Their trips can still be in the timetable.
    suspended: {
      for (final l in usable)
        for (final line in l.catalog!.lines)
          if (Line(line).suspended)
            for (final r in l.catalog!.routesByLine[line['id']] ?? const []) r['id'] as String,
    },
    stations: <PlannerStation>[
      for (final s in stations)
        (
          id: s.id,
          point: (lat: s.lat, lon: s.lon),
          canTake: s.renting && (!soon || s.mechanical + s.electric > 0),
          canReturn: s.returning && (!soon || s.docks > 0),
        ),
    ],
    from: from,
    to: to,
    when: when,
  );
  final found = await compute(_search, job); // Another isolate on mobile, inline on web.

  final lines = <String, Line>{}, stops = <String, Stop>{};
  for (final ride in found.itineraries.expand((i) => i.rides)) {
    final catalog = usable.firstWhere((l) => l.source == Sources.of(ride.routeId)).catalog!;
    final line = catalog.lineById[catalog.routeById[ride.routeId]?['line_id']];
    if (line != null) lines[ride.routeId] = Line(line);
    for (final (id, _) in ride.stops) {
      stops[id] ??= Stop(catalog.stopById[id]!);
    }
  }
  return Journeys(
    found.itineraries,
    lines: lines,
    stops: stops,
    stations: {for (final s in stations) s.id: s},
    missing: [
      for (final l in loaded)
        if (!usable.contains(l)) l.source.name,
    ],
    stopsNearFrom: found.nearFrom,
    stopsNearTo: found.nearTo,
  );
}
