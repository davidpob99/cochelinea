import '../catalog.dart';
import '../models.dart';
import 'gtfs_realtime.dart';

/// Catalog of a GTFS source plus its timetable, as written by tool/build_gtfs.dart.
class GtfsCatalog extends Catalog {
  final GtfsSchedule schedule;
  GtfsCatalog(super.data) : schedule = GtfsSchedule(data['schedule']);
}

/// Trips that serve the same stops in the same order.
class _Pattern {
  final String routeId;
  final String? headsign;
  final List<String> stops;
  final List<int> sequences;
  _Pattern(Map j)
    : routeId = j['route'],
      headsign = j['headsign'],
      stops = (j['stops'] as List).cast(),
      sequences = (j['seqs'] as List).cast();
}

class _Trip {
  final String id;
  final int service, start;
  final _Pattern pattern;

  /// Seconds from [start] to each stop.
  final List<int> offsets;
  _Trip(this.id, this.service, this.start, this.pattern, this.offsets);
}

class GtfsSchedule {
  /// ISO date → instant GTFS times count from, in UTC seconds.
  final Map<String, int> days;
  final Map<String, Set<int>> _services;
  final _tripById = <String, _Trip>{};
  final _tripsByRoute = <String, List<_Trip>>{}, _tripsByStop = <String, List<_Trip>>{};

  GtfsSchedule(Map data)
    : days = (data['days'] as Map).cast(),
      _services = {
        for (final e in (data['services'] as Map).entries) e.key as String: (e.value as List).cast<int>().toSet(),
      } {
    final patterns = [for (final p in data['patterns']) _Pattern(p)];
    final profiles = [for (final [p, offsets] in data['profiles']) (patterns[p], (offsets as List).cast<int>())];
    for (final [id, service, profile, start] in data['trips']) {
      final (pattern, offsets) = profiles[profile];
      final trip = _Trip(id, service, start, pattern, offsets);
      _tripById[trip.id] = trip;
      _tripsByRoute.putIfAbsent(pattern.routeId, () => []).add(trip);
      for (final stop in pattern.stops.toSet()) {
        _tripsByStop.putIfAbsent(stop, () => []).add(trip);
      }
    }
  }

  DateTime _at(String date, _Trip t, int index) =>
      DateTime.fromMillisecondsSinceEpoch((days[date]! + t.start + t.offsets[index]) * 1000, isUtc: true);

  bool _runs(_Trip t, String date) => _services[date]?.contains(t.service) ?? false;

  DayTrips tripsOn(String routeId, String date) => DayTrips(
    [
      for (final t in _tripsByRoute[routeId] ?? const <_Trip>[])
        if (_runs(t, date)) Trip(id: t.id, departure: _at(date, t, 0), arrival: _at(date, t, t.offsets.length - 1)),
    ]..sort((a, b) => a.departure.compareTo(b.departure)),
    published: days.containsKey(date),
  );

  List<(String, DateTime)> stopTimes(String tripId, String date) {
    final t = _tripById[tripId];
    if (t == null || !days.containsKey(date)) return const [];
    return [for (final (i, stop) in t.pattern.stops.indexed) (stop, _at(date, t, i))];
  }

  /// Departures at a stop from [now] on, corrected with the live [delays].
  List<Departure> departures(Catalog c, String stopId, DateTime now, Map<String, TripDelay> delays) {
    // Yesterday's service goes on after midnight (times over 24:00).
    final today = DateTime.utc(now.year, now.month, now.day);
    final out = <Departure>[];
    for (final date in [isoDate(today.subtract(const Duration(days: 1))), isoDate(today)]) {
      if (!days.containsKey(date)) continue;
      for (final t in _tripsByStop[stopId] ?? const <_Trip>[]) {
        if (!_runs(t, date)) continue;
        final live = delays[GtfsRealtime.key(t.id, date)] ?? delays[GtfsRealtime.key(t.id, '')];
        if (live?.cancelled ?? false) continue;
        final p = t.pattern;
        // Nobody boards at the last stop.
        for (var i = 0; i < p.stops.length - 1; i++) {
          if (p.stops[i] != stopId || (live?.skipped.contains(p.sequences[i]) ?? false)) continue;
          final delay = live?.delayAt(p.sequences[i], (sequence) {
            final at = p.sequences.indexOf(sequence);
            return at < 0 ? null : _at(date, t, at);
          });
          final time = _at(date, t, i).add(delay ?? Duration.zero);
          if (time.isBefore(now)) continue;
          final lineId = c.routeById[p.routeId]?['line_id'];
          out.add(
            Departure(
              routeId: p.routeId,
              lineId: lineId,
              lineCode: c.lineById[lineId]?['code'],
              headsign: p.headsign ?? c.routeById[p.routeId]?['headsign'],
              time: time,
              live: delay != null,
            ),
          );
        }
      }
    }
    return out..sort((a, b) => a.time.compareTo(b.time));
  }
}
