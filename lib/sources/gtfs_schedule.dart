import '../catalog.dart';
import '../models.dart';
import 'gtfs_realtime.dart';

/// Catalog of a GTFS source plus its timetable, as written by tool/build_gtfs.dart.
class GtfsCatalog extends Catalog {
  final GtfsSchedule schedule;
  GtfsCatalog(super.data) : schedule = GtfsSchedule(data['schedule']);
}

/// Trips that serve the same stops in the same order.
class TripPattern {
  final String routeId;
  final String? headsign;
  final List<String> stops;
  final List<int> sequences;

  /// Positions where passengers cannot get on or off.
  final Set<int> noBoard, noAlight;
  TripPattern(Map j)
    : routeId = j['route'],
      headsign = j['headsign'],
      stops = (j['stops'] as List).cast(),
      sequences = (j['seqs'] as List).cast(),
      noBoard = {...?(j['no_board'] as List?)?.cast()},
      noAlight = {...?(j['no_alight'] as List?)?.cast()};
}

/// A trip of the timetable, on every day its service runs.
class ScheduledTrip {
  final String id;
  final int service, start;
  final TripPattern pattern;

  /// Seconds from [start] to each stop.
  final List<int> offsets;
  ScheduledTrip(this.id, this.service, this.start, this.pattern, this.offsets);
}

/// A trip calling at a stop on one day of the timetable.
typedef StopCall = ({String routeId, String date, DateTime start, DateTime time, String? headsign});

class GtfsSchedule {
  /// What its vehicles can reach, in km/h. Above that, the data is wrong.
  final int maxSpeed;

  /// ISO date → instant GTFS times count from, in UTC seconds.
  final Map<String, int> days;
  final Map<String, Set<int>> _services;
  final _tripById = <String, ScheduledTrip>{};
  final _tripsByRoute = <String, List<ScheduledTrip>>{}, _tripsByStop = <String, List<ScheduledTrip>>{};

  GtfsSchedule(Map data)
    : maxSpeed = data['max_speed'] ?? 120,
      days = (data['days'] as Map).cast(),
      _services = {
        for (final e in (data['services'] as Map).entries) e.key as String: (e.value as List).cast<int>().toSet(),
      } {
    final patterns = [for (final p in data['patterns']) TripPattern(p)];
    final profiles = [for (final [p, offsets] in data['profiles']) (patterns[p], (offsets as List).cast<int>())];
    for (final [id, service, profile, start] in data['trips']) {
      final (pattern, offsets) = profiles[profile];
      final trip = ScheduledTrip(id, service, start, pattern, offsets);
      _tripById[trip.id] = trip;
      _tripsByRoute.putIfAbsent(pattern.routeId, () => []).add(trip);
      for (final stop in pattern.stops.toSet()) {
        _tripsByStop.putIfAbsent(stop, () => []).add(trip);
      }
    }
  }

  DateTime _at(String date, ScheduledTrip t, int index) =>
      DateTime.fromMillisecondsSinceEpoch((days[date]! + t.start + t.offsets[index]) * 1000, isUtc: true);

  /// Limits of a live update to be believed.
  static const _maxEarly = Duration(minutes: 15), _maxLate = Duration(hours: 12);

  Iterable<ScheduledTrip> get trips => _tripById.values;

  bool runs(ScheduledTrip t, String date) => _services[date]?.contains(t.service) ?? false;

  DayTrips tripsOn(String routeId, String date) => DayTrips(
    [
      for (final t in _tripsByRoute[routeId] ?? const <ScheduledTrip>[])
        if (runs(t, date)) Trip(id: t.id, departure: _at(date, t, 0), arrival: _at(date, t, t.offsets.length - 1)),
    ]..sort((a, b) => a.departure.compareTo(b.departure)),
    published: days.containsKey(date),
  );

  /// See [TransitSource.nextService].
  NextService? nextService(List<String> routeIds, DateTime after, DateTime last) {
    DateTime? until;
    var gap = false, skipped = false;
    for (var day = nextDay(after); !day.isAfter(last); day = nextDay(day)) {
      final date = isoDate(day);
      if (!days.containsKey(date)) {
        gap = true;
        continue;
      }
      until = day;
      skipped = gap;
      final trips = [for (final id in routeIds) ...tripsOn(id, date).trips];
      if (trips.isNotEmpty) return NextService(found: (day, earliest(trips)), until: day, skipped: skipped);
    }
    return until == null ? null : NextService(until: until, skipped: skipped);
  }

  List<(String, DateTime)> stopTimes(String tripId, String date) {
    final t = _tripById[tripId];
    if (t == null || !days.containsKey(date)) return const [];
    return [for (final (i, stop) in t.pattern.stops.indexed) (stop, _at(date, t, i))];
  }

  /// Departures of [trips] from a stop after [now], day by day.
  Iterable<StopCall> _calls(List<ScheduledTrip> trips, String stopId, List<String> dates, DateTime now) sync* {
    for (final date in dates) {
      yield* [
        for (final t in trips)
          if (runs(t, date))
            // Nobody boards at the last stop.
            for (var i = 0; i < t.pattern.stops.length - 1; i++)
              if (t.pattern.stops[i] == stopId && !t.pattern.noBoard.contains(i))
                if (_at(date, t, i) case final time when !time.isBefore(now))
                  (
                    routeId: t.pattern.routeId,
                    date: date,
                    start: _at(date, t, 0),
                    time: time,
                    headsign: t.pattern.headsign,
                  ),
      ]..sort((a, b) => a.time.compareTo(b.time));
    }
  }

  /// See [TransitSource.laterDepartures]. [confirm] gives the right time of a call, or null if
  /// there is none after all. With [allShown], [shown] has every line with departures left in
  /// today's service: the trips it still has for the others are cancelled or already gone.
  Future<List<LaterDeparture>> laterDepartures(
    Catalog c,
    String stopId,
    DateTime now, {
    Set<String> shown = const {},
    bool allShown = false,
    Future<DateTime?> Function(StopCall call)? confirm,
  }) async {
    final byLine = <String, List<ScheduledTrip>>{};
    for (final t in _tripsByStop[stopId] ?? const <ScheduledTrip>[]) {
      final line = c.lineById[c.routeById[t.pattern.routeId]?['line_id']];
      // The trips of a suspended line can still be in the timetable.
      if (line == null || shown.contains(line['id']) || Line(line).suspended) continue;
      byLine.putIfAbsent(line['id'], () => []).add(t);
    }
    // Yesterday's service goes on after midnight.
    final today = isoDate(now.toLocal()), yesterday = isoDate(nextDay(now.toLocal(), -1));
    final dates = [
      for (final d in days.keys)
        if (allShown ? d.compareTo(today) > 0 : d.compareTo(yesterday) >= 0) d,
    ]..sort();

    bool skips(String date) {
      for (var d = now.toLocal(); isoDate(d).compareTo(date) < 0; d = nextDay(d)) {
        if (!days.containsKey(isoDate(d))) return true;
      }
      return false;
    }

    Future<LaterDeparture?> next(String lineId, List<ScheduledTrip> trips) async {
      for (final call in _calls(trips, stopId, dates, now)) {
        final time = confirm == null ? call.time : await confirm(call);
        if (time == null) continue;
        if (isoDate(time.toLocal()) == today) return null;
        final route = c.routeById[call.routeId];
        return (
          departure: Departure(
            routeId: call.routeId,
            lineId: lineId,
            lineCode: c.lineById[lineId]?['code'],
            headsign: call.headsign ?? route?['headsign'] ?? route?['name'],
            time: time,
          ),
          skipped: skips(call.date),
        );
      }
      return null;
    }

    final found = await Future.wait([for (final e in byLine.entries) next(e.key, e.value)]);
    return [...found.nonNulls]..sort((a, b) => a.departure.time.compareTo(b.departure.time));
  }

  /// Departures at a stop from [now] on, corrected with the live [delays]. Also those of the
  /// last [late] time, for sources that find out later whether they are still to come.
  List<Departure> departures(
    Catalog c,
    String stopId,
    DateTime now,
    Map<String, TripDelay> delays, {
    Duration late = Duration.zero,
  }) {
    final since = now.subtract(late);
    // Yesterday's service goes on after midnight (times over 24:00).
    final today = DateTime.utc(now.year, now.month, now.day);
    final out = <Departure>[];
    for (final date in [isoDate(today.subtract(const Duration(days: 1))), isoDate(today)]) {
      if (!days.containsKey(date)) continue;
      for (final t in _tripsByStop[stopId] ?? const <ScheduledTrip>[]) {
        if (!runs(t, date)) continue;
        final p = t.pattern;
        final live = (delays[GtfsRealtime.key(t.id, date)] ?? delays[GtfsRealtime.key(t.id, '')])?.on(
          p.stops,
          p.sequences,
        );
        if (live?.cancelled ?? false) continue;
        // Nobody boards at the last stop.
        for (var i = 0; i < p.stops.length - 1; i++) {
          if (p.stops[i] != stopId || p.noBoard.contains(i) || (live?.skipped.contains(p.sequences[i]) ?? false)) {
            continue;
          }
          var delay = live?.delayAt(p.sequences[i], (sequence) {
            final at = p.sequences.indexOf(sequence);
            return at < 0 ? null : _at(date, t, at);
          });
          // It may be wrong or, without a date, about the same trip of another day.
          if (delay != null && (delay < -_maxEarly || delay > _maxLate)) delay = null;
          final time = _at(date, t, i).add(delay ?? Duration.zero);
          if (time.isBefore(since)) continue;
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
