import 'dart:math';
import 'dart:typed_data';

import '../sources/gtfs_schedule.dart';

typedef Point = ({double lat, double lon});

/// People do not walk in a straight line, nor run.
const _detour = 1.3, _walkSpeed = 1.25; // m/s
const _maxAccess = 1500.0, _maxTransferWalk = 500.0, _maxDirectWalk = 2500.0; // m, straight
const _maxRides = 4;

/// Bikes in a city, with the time to take and return them. Same detour as on foot.
const _cycleSpeed = 3.6, _maxCycle = 6000.0, _maxToStation = 800.0;
const _bikeHandling = 120;

/// What a bike has to save to be offered.
const _bikeWorth = Duration(minutes: 5);

/// Time to change vehicles, on top of any walk.
const _changeTime = 120;
const _never = 1 << 30;

/// Longest wait between two buses: more than this is spending the night at a station.
const _maxWait = Duration(hours: 4);

/// Leaving this much earlier (s) is not worth an option of its own.
const _sameStart = 180;

/// Buscyl's data has misplaced stops and made-up times. Faster than the vehicles can go
/// (km/h) in a straight line, with a minute for rounding, is one of those.
const _minHop = 2000.0;

bool _possible(Point a, Point b, int seconds, int maxSpeed) {
  final distance = metres(a, b);
  return distance <= _minHop || distance <= maxSpeed / 3.6 * (seconds + 60);
}

/// Positions of the stops a trip can really serve at those times; empty if too few make sense.
/// Those without a known place are left out.
List<int> credibleStops(List<Point?> stops, List<int> times, {int maxSpeed = 120}) {
  final known = [
    for (var i = 0; i < stops.length; i++)
      if (stops[i] != null) i,
  ];
  bool follows(int i, int j) => _possible(stops[i]!, stops[j]!, times[j] - times[i], maxSpeed);
  var fine = true;
  for (var k = 1; k < known.length && fine; k++) {
    fine = follows(known[k - 1], known[k]);
  }
  if (fine) return known;
  // Longest run of stops that agree with each other.
  final length = List.filled(known.length, 1), before = List.filled(known.length, -1);
  var end = 0;
  for (var k = 0; k < known.length; k++) {
    for (var j = 0; j < k; j++) {
      if (length[j] + 1 <= length[k] || !follows(known[j], known[k])) continue;
      length[k] = length[j] + 1;
      before[k] = j;
    }
    if (length[k] > length[end]) end = k;
  }
  if (length[end] < known.length * 0.8) return const [];
  final kept = <int>[];
  for (var k = end; k >= 0; k = before[k]) {
    kept.insert(0, known[k]);
  }
  return kept;
}

double metres(Point a, Point b) {
  const rad = pi / 180, earth = 6371000.0;
  final x = (b.lon - a.lon) * rad * cos((a.lat + b.lat) / 2 * rad), y = (b.lat - a.lat) * rad;
  return earth * sqrt(x * x + y * y);
}

int _walkSeconds(double metres) => (metres * _detour / _walkSpeed).round();

sealed class Leg {
  final DateTime start, end;
  const Leg(this.start, this.end);
}

class WalkLeg extends Leg {
  /// Null at the origin or the destination of the journey.
  final String? fromStop, toStop;

  /// The bike station it leads to, if any.
  final String? toStation;
  final Point from, to;
  const WalkLeg(
    super.start,
    super.end, {
    this.fromStop,
    this.toStop,
    this.toStation,
    required this.from,
    required this.to,
  });

  /// Estimated distance on foot.
  int get distance => (metres(from, to) * _detour).round();
}

class BikeLeg extends Leg {
  final String fromStation, toStation;
  final Point from, to;
  const BikeLeg(super.start, super.end, this.fromStation, this.toStation, {required this.from, required this.to});

  /// Estimated distance.
  int get distance => (metres(from, to) * _detour).round();
}

/// A bike station: whether there are bikes to take and docks to return them.
typedef PlannerStation = ({String id, Point point, bool canTake, bool canReturn});

/// A walk, or a bike ride if it goes between stations.
class _Part {
  final Point from, to;
  final int seconds;
  final String? fromStation, toStation;
  const _Part(this.from, this.to, this.seconds, [this.fromStation, this.toStation]);
  _Part.walk(Point from, Point to) : this(from, to, _walkSeconds(metres(from, to)));
}

/// How to get to the first stop or from the last one: on foot, or as [parts] say.
class _Link {
  final int seconds;
  final List<_Part>? parts;
  const _Link(this.seconds, [this.parts]);
}

class RideLeg extends Leg {
  final String routeId;
  final String? headsign;

  /// Every stop from boarding to getting off, with its time.
  final List<(String, DateTime)> stops;
  RideLeg(this.routeId, this.headsign, this.stops) : super(stops.first.$2, stops.last.$2);
}

class Itinerary {
  final List<Leg> legs;
  const Itinerary(this.legs);

  DateTime get start => legs.first.start;
  DateTime get end => legs.last.end;
  Duration get duration => end.difference(start);
  Iterable<RideLeg> get rides => legs.whereType<RideLeg>();

  /// Between vehicles, bikes included.
  int get changes => max(0, legs.where((l) => l is! WalkLeg).length - 1);

  Duration get longestWait {
    var longest = Duration.zero;
    for (var i = 1; i < legs.length; i++) {
      final wait = legs[i].start.difference(legs[i - 1].end);
      if (wait > longest) longest = wait;
    }
    return longest;
  }
}

/// Trips over the same stops in which none overtakes another, by time.
class _Track {
  final TripPattern pattern;
  final List<int> stops;
  final trips = <Int32List>[];
  _Track(this.pattern, this.stops);

  bool canBoard(int i) => !pattern.noBoard.contains(i);
  bool canAlight(int i) => !pattern.noAlight.contains(i);

  bool accepts(Int32List times) {
    if (trips.isEmpty) return true;
    final last = trips.last;
    for (var i = 0; i < times.length; i++) {
      if (times[i] < last[i]) return false;
    }
    return true;
  }

  /// First trip leaving the stop at [i] at [time] or later.
  int firstFrom(int i, int time) {
    var low = 0, high = trips.length;
    while (low < high) {
      final mid = (low + high) >> 1;
      trips[mid][i] < time ? low = mid + 1 : high = mid;
    }
    return low;
  }
}

typedef _Ride = ({_Track track, int trip, int board, int alight});

/// Everything that runs around a day, ready to search. Times are seconds from [_base].
class Network {
  final int _base;
  final _ids = <String>[], _points = <Point>[];
  final _tracks = <_Track>[];

  /// (track, position) of each stop.
  final _tracksAt = <List<(int, int)>>[];
  final _grid = <(int, int), List<int>>{};
  final _near = <int, List<(int, int)>>{};

  /// [day] is a calendar day; the night before and the next morning are included.
  factory Network(
    Iterable<GtfsSchedule> schedules,
    Point? Function(String stopId) locate,
    DateTime day, {
    Set<String> suspendedRoutes = const {},
  }) {
    final dates = [
      for (final d in [-1, 0, 1]) DateTime.utc(day.year, day.month, day.day + d).toIso8601String().substring(0, 10),
    ];
    final network = Network._(DateTime.utc(day.year, day.month, day.day).millisecondsSinceEpoch ~/ 1000);
    final index = <String, int?>{};
    int? stopIndex(String id) => index.putIfAbsent(id, () {
      final point = locate(id);
      return point == null ? null : network._addStop(id, point);
    });
    for (final schedule in schedules) {
      network._add(schedule, dates, stopIndex, suspendedRoutes);
    }
    return network;
  }

  Network._(this._base);

  static const _cell = 0.01; // Degrees: over 800 m wide in Spain, more than a transfer walk.
  static (int, int) _cellOf(Point p) => ((p.lat / _cell).floor(), (p.lon / _cell).floor());

  int _addStop(String id, Point point) {
    _ids.add(id);
    _points.add(point);
    _tracksAt.add([]);
    _grid.putIfAbsent(_cellOf(point), () => []).add(_ids.length - 1);
    return _ids.length - 1;
  }

  void _add(GtfsSchedule schedule, List<String> dates, int? Function(String) stopIndex, Set<String> suspended) {
    final times = <(TripPattern, String), (List<int>, List<Int32List>)>{};
    final stopsOf = <TripPattern, List<int>>{};
    final served = Map<List<int>, (List<int>, String)>.identity(); // Trips share their offsets.
    for (final date in dates) {
      final start = schedule.days[date];
      if (start == null) continue;
      for (final t in schedule.trips) {
        if (!schedule.runs(t, date) || suspended.contains(t.pattern.routeId)) continue;
        final stops = stopsOf[t.pattern] ??= [for (final id in t.pattern.stops) stopIndex(id) ?? -1];
        final (kept, key) = served[t.offsets] ??= () {
          final kept = credibleStops(
            [for (final s in stops) s < 0 ? null : _points[s]],
            t.offsets,
            maxSpeed: schedule.maxSpeed,
          );
          return (kept, kept.join(','));
        }();
        if (kept.length < 2) continue;
        final from = start - _base + t.start;
        final at = Int32List(t.offsets.length);
        for (var i = 0; i < at.length; i++) {
          at[i] = from + t.offsets[i];
        }
        times.putIfAbsent((t.pattern, key), () => (kept, [])).$2.add(at);
      }
    }
    for (final MapEntry(key: (pattern, _), value: (kept, trips)) in times.entries) {
      final stops = List.filled(pattern.stops.length, -1);
      for (final i in kept) {
        stops[i] = stopsOf[pattern]![i];
      }
      final tracks = <_Track>[];
      for (final trip in trips..sort((a, b) => a[0] - b[0])) {
        var track = tracks.where((t) => t.accepts(trip)).firstOrNull;
        if (track == null) tracks.add(track = _Track(pattern, stops));
        track.trips.add(trip);
      }
      for (final track in tracks) {
        for (final (i, s) in stops.indexed) {
          if (s >= 0) _tracksAt[s].add((_tracks.length, i));
        }
        _tracks.add(track);
      }
    }
  }

  /// Stops at walking distance of [stop], itself included, with the seconds to get there.
  List<(int, int)> _transfers(int stop) => _near[stop] ??= () {
    final (y, x) = _cellOf(_points[stop]);
    return [
      for (var dy = -1; dy <= 1; dy++)
        for (var dx = -1; dx <= 1; dx++)
          for (final s in _grid[(y + dy, x + dx)] ?? const <int>[])
            if (s == stop)
              (s, 0)
            else if (metres(_points[stop], _points[s]) case final m when m <= _maxTransferWalk)
              (s, _walkSeconds(m)),
    ];
  }();

  Map<int, int> _around(Point p) => {
    for (final (i, q) in _points.indexed)
      if (metres(p, q) case final m when m <= _maxAccess) i: _walkSeconds(m),
  };

  bool hasStopsNear(Point p) => _points.any((q) => metres(p, q) <= _maxAccess);

  DateTime _time(int seconds) => DateTime.fromMillisecondsSinceEpoch((_base + seconds) * 1000, isUtc: true);

  /// Best ways to go leaving at [when] or later, by departure: each leaves later, arrives
  /// earlier or has fewer changes than the others. The ones by bike come on top of those
  /// without it, if they save time.
  List<Itinerary> plan(Point from, Point to, DateTime when, {int limit = 5, List<PlannerStation> stations = const []}) {
    final direct = metres(from, to);
    final walking = direct <= _maxDirectWalk ? _walkSeconds(direct) : null;
    final access = {for (final e in _around(from).entries) e.key: _Link(e.value)};
    final egress = {for (final e in _around(to).entries) e.key: _Link(e.value)};
    final found = _options(access, egress, from, to, when, limit, (o) {
      return walking == null || o.duration.inSeconds < walking;
    });

    final start = _bikesFrom(from, stations), end = _bikesTo(to, stations);
    final cycling = _byBike(start, to, when);
    final withBike = <Itinerary>[];
    final byBike = _withBikes(access, start, leaving: true), toBike = _withBikes(egress, end, leaving: false);
    if (byBike.length + toBike.length > 0) {
      withBike.addAll(
        _options({...access, ...byBike}, {...egress, ...toBike}, from, to, when, 3, (o) {
          if (!o.legs.any((l) => l is BikeLeg)) return false;
          if (walking != null && o.duration.inSeconds >= walking) return false;
          if (cycling != null && o.duration >= cycling.duration) return false;
          return !found.any((f) => o.start.difference(f.start) <= _bikeWorth && f.end.difference(o.end) <= _bikeWorth);
        }),
      );
    }
    return [
      if (walking != null)
        Itinerary([
          WalkLeg(
            when,
            when.add(Duration(seconds: walking)),
            from: from,
            to: to,
          ),
        ]),
      if (cycling != null && (walking == null || cycling.duration.inSeconds + _bikeWorth.inSeconds <= walking)) cycling,
      ...[...found, ...withBike]
        ..sort((a, b) => a.start != b.start ? a.start.compareTo(b.start) : a.end.compareTo(b.end)),
    ];
  }

  List<Itinerary> _options(
    Map<int, _Link> access,
    Map<int, _Link> egress,
    Point from,
    Point to,
    DateTime when,
    int limit,
    bool Function(Itinerary) accepts,
  ) {
    final found = <Itinerary>[];
    var time = (when.millisecondsSinceEpoch / 1000).ceil() - _base;
    // Each search starts just after the first departure of the previous one.
    for (var i = 0; i < limit * 3 && found.length <= limit; i++) {
      final options = [for (final rides in _search(access, egress, time)) _itinerary(rides, access, egress, from, to)];
      if (options.isEmpty) break;
      for (final o in options) {
        if (o.longestWait > _maxWait || !accepts(o) || found.any((f) => _covers(f, o))) continue;
        found
          ..removeWhere((f) => _covers(o, f))
          ..add(o);
      }
      final next = options.map((o) => o.start.millisecondsSinceEpoch ~/ 1000 - _base).reduce(min) + 1;
      time = max(time + 1, next);
    }
    found.sort((a, b) => a.start != b.start ? a.start.compareTo(b.start) : a.end.compareTo(b.end));
    return found.take(limit).toList();
  }

  /// Quickest way from [origin] to each station by bike, as its legs.
  static Map<PlannerStation, List<_Part>> _bikesFrom(Point origin, List<PlannerStation> stations) {
    final out = <PlannerStation, List<_Part>>{};
    final near = [
      for (final s in stations)
        if (s.canTake && metres(origin, s.point) <= _maxToStation) s,
    ];
    for (final b in stations.where((s) => s.canReturn)) {
      for (final a in near) {
        final parts = _cycle(a, b);
        if (parts == null) continue;
        final all = [_Part.walk(origin, a.point), parts];
        if (out[b] == null || _seconds(all) < _seconds(out[b]!)) out[b] = all;
      }
    }
    return out;
  }

  /// Quickest way by bike from each station to [destination].
  static Map<PlannerStation, List<_Part>> _bikesTo(Point destination, List<PlannerStation> stations) {
    final out = <PlannerStation, List<_Part>>{};
    final near = [
      for (final s in stations)
        if (s.canReturn && metres(destination, s.point) <= _maxToStation) s,
    ];
    for (final a in stations.where((s) => s.canTake)) {
      for (final b in near) {
        final parts = _cycle(a, b);
        if (parts == null) continue;
        final all = [parts, _Part.walk(b.point, destination)];
        if (out[a] == null || _seconds(all) < _seconds(out[a]!)) out[a] = all;
      }
    }
    return out;
  }

  static _Part? _cycle(PlannerStation a, PlannerStation b) {
    final distance = metres(a.point, b.point);
    if (a.id == b.id || distance > _maxCycle) return null;
    return _Part(a.point, b.point, (distance * _detour / _cycleSpeed).round() + _bikeHandling, a.id, b.id);
  }

  static int _seconds(List<_Part> parts) => parts.fold(0, (sum, p) => sum + p.seconds);

  Itinerary? _byBike(Map<PlannerStation, List<_Part>> start, Point to, DateTime when) {
    List<_Part>? best;
    start.forEach((station, parts) {
      if (metres(station.point, to) > _maxToStation) return;
      final all = [...parts, _Part.walk(station.point, to)];
      if (best == null || _seconds(all) < _seconds(best!)) best = all;
    });
    if (best == null) return null;
    final legs = <Leg>[];
    _addParts(legs, best!, (when.millisecondsSinceEpoch / 1000).ceil() - _base);
    return Itinerary(legs);
  }

  /// Stops worth cycling to or from, because walking takes much longer or is too far.
  Map<int, _Link> _withBikes(Map<int, _Link> onFoot, Map<PlannerStation, List<_Part>> bikes, {required bool leaving}) {
    final out = <int, _Link>{};
    bikes.forEach((station, parts) {
      final (y, x) = _cellOf(station.point);
      for (var dy = -1; dy <= 1; dy++) {
        for (var dx = -1; dx <= 1; dx++) {
          for (final s in _grid[(y + dy, x + dx)] ?? const <int>[]) {
            if (metres(station.point, _points[s]) > _maxTransferWalk) continue;
            final all = leaving
                ? [...parts, _Part.walk(station.point, _points[s])]
                : [_Part.walk(_points[s], station.point), ...parts];
            final seconds = _seconds(all);
            if (seconds + _bikeWorth.inSeconds > (onFoot[s]?.seconds ?? _never)) continue;
            if (seconds < (out[s]?.seconds ?? _never)) out[s] = _Link(seconds, all);
          }
        }
      }
    });
    return out;
  }

  void _addParts(List<Leg> legs, List<_Part> parts, int start, {String? firstStop, String? lastStop}) {
    var at = start;
    for (final (i, p) in parts.indexed) {
      final begin = _time(at), end = _time(at += p.seconds);
      if (p.fromStation != null) {
        legs.add(BikeLeg(begin, end, p.fromStation!, p.toStation!, from: p.from, to: p.to));
      } else if (p.seconds > 0) {
        legs.add(
          WalkLeg(
            begin,
            end,
            fromStop: i == 0 ? firstStop : null,
            toStop: i == parts.length - 1 ? lastStop : null,
            toStation: i + 1 < parts.length ? parts[i + 1].fromStation : null,
            from: p.from,
            to: p.to,
          ),
        );
      }
    }
  }

  /// Whether [a] is at least as good as [b] in everything, give or take a few minutes at home.
  static bool _covers(Itinerary a, Itinerary b) =>
      b.start.difference(a.start).inSeconds <= _sameStart && !a.end.isAfter(b.end) && a.changes <= b.changes;

  /// RAPTOR: round k finds the earliest arrival everywhere with k rides. Returns the rides to
  /// the destination of each round that improves on the previous ones.
  List<List<_Ride>> _search(Map<int, _Link> access, Map<int, _Link> egress, int time) {
    final n = _ids.length;
    // By round: when one can board at a stop, the stop where the last ride ended, and that ride.
    var ready = Int32List(n)..fillRange(0, n, _never);
    final cameFrom = [Int32List(n)], arrivedBy = <Map<int, _Ride>>[{}];
    final bestReady = Int32List(n)..fillRange(0, n, _never), bestArrival = Int32List(n)..fillRange(0, n, _never);
    var marked = <int>[];
    access.forEach((s, link) {
      ready[s] = bestReady[s] = time + link.seconds;
      marked.add(s);
    });
    var bestEnd = _never;
    final results = <List<_Ride>>[];

    for (var round = 1; round <= _maxRides && marked.isNotEmpty; round++) {
      final firstStop = <int, int>{};
      for (final s in marked) {
        for (final (track, i) in _tracksAt[s]) {
          if (i < (firstStop[track] ?? _never)) firstStop[track] = i;
        }
      }
      final arrival = <int, int>{}, by = <int, _Ride>{};
      firstStop.forEach((t, first) {
        final track = _tracks[t];
        var trip = track.trips.length, board = -1;
        for (var i = first; i < track.stops.length; i++) {
          final s = track.stops[i];
          if (s < 0) continue;
          if (board >= 0 && track.canAlight(i)) {
            final at = track.trips[trip][i];
            if (at < bestArrival[s] && at < bestEnd) {
              bestArrival[s] = arrival[s] = at;
              by[s] = (track: track, trip: trip, board: board, alight: i);
            }
          }
          if (ready[s] < _never && track.canBoard(i)) {
            final earlier = track.firstFrom(i, ready[s]);
            if (earlier < trip) {
              trip = earlier;
              board = i;
            }
          }
        }
      });

      int? last;
      arrival.forEach((s, at) {
        final walk = egress[s]?.seconds;
        if (walk != null && at + walk < bestEnd) {
          bestEnd = at + walk;
          last = s;
        }
      });
      arrivedBy.add(by);
      if (last case final stop?) {
        final rides = <_Ride>[];
        for (var k = round, s = stop; k > 0; k--) {
          final ride = arrivedBy[k][s]!;
          rides.insert(0, ride);
          s = cameFrom[k - 1][ride.track.stops[ride.board]];
        }
        results.add(rides);
      }

      final next = Int32List(n)..fillRange(0, n, _never), from = Int32List(n);
      final improved = <int>{};
      arrival.forEach((s, at) {
        for (final (to, walk) in _transfers(s)) {
          final can = at + walk + _changeTime;
          if (can < bestReady[to] && can < bestEnd) {
            bestReady[to] = next[to] = can;
            from[to] = s;
            improved.add(to);
          }
        }
      });
      ready = next;
      cameFrom.add(from);
      marked = improved.toList();
    }
    return results;
  }

  /// Same vehicles, but boarding and changing where it suits best.
  Itinerary _itinerary(List<_Ride> found, Map<int, _Link> access, Map<int, _Link> egress, Point from, Point to) {
    final rides = [...found];
    // The search boards as early as it can on the line: leave home as late as possible instead.
    final first = rides.first;
    var board = first.board, leave = -_never;
    for (var i = 0; i < first.alight; i++) {
      final walk = access[first.track.stops[i]]?.seconds;
      if (walk == null || !first.track.canBoard(i)) continue;
      final at = first.track.trips[first.trip][i] - walk;
      if (at > leave) (board, leave) = (i, at);
    }
    rides[0] = (track: first.track, trip: first.trip, board: board, alight: first.alight);
    // Change where there is the least to walk.
    for (var k = 0; k + 1 < rides.length; k++) {
      final a = rides[k], b = rides[k + 1];
      var best = _never, alight = a.alight, boardNext = b.board;
      for (var i = a.board + 1; i < a.track.stops.length; i++) {
        if (a.track.stops[i] < 0 || !a.track.canAlight(i)) continue;
        final walks = {for (final (s, walk) in _transfers(a.track.stops[i])) s: walk};
        for (var j = 0; j < b.alight; j++) {
          final walk = walks[b.track.stops[j]];
          if (walk == null || walk >= best || !b.track.canBoard(j)) continue;
          if (a.track.trips[a.trip][i] + walk + _changeTime > b.track.trips[b.trip][j]) continue;
          (best, alight, boardNext) = (walk, i, j);
        }
      }
      rides[k] = (track: a.track, trip: a.trip, board: a.board, alight: alight);
      rides[k + 1] = (track: b.track, trip: b.trip, board: boardNext, alight: b.alight);
    }

    final legs = <Leg>[];
    void walk(int start, int seconds, {int? a, int? b}) {
      if (seconds == 0) return;
      legs.add(
        WalkLeg(
          _time(start),
          _time(start + seconds),
          fromStop: a == null ? null : _ids[a],
          toStop: b == null ? null : _ids[b],
          from: a == null ? from : _points[a],
          to: b == null ? to : _points[b],
        ),
      );
    }

    for (final (k, r) in rides.indexed) {
      final times = r.track.trips[r.trip];
      final here = r.track.stops[r.board];
      if (k == 0) {
        final link = access[here]!;
        final start = times[r.board] - link.seconds;
        if (link.parts case final parts?) {
          _addParts(legs, parts, start, lastStop: _ids[here]);
        } else {
          walk(start, link.seconds, b: here);
        }
      } else {
        final before = rides[k - 1];
        final there = before.track.stops[before.alight];
        final seconds = _transfers(there).firstWhere((t) => t.$1 == here).$2;
        walk(before.track.trips[before.trip][before.alight], seconds, a: there, b: here);
      }
      legs.add(
        RideLeg(r.track.pattern.routeId, r.track.pattern.headsign, [
          for (var i = r.board; i <= r.alight; i++)
            if (r.track.stops[i] >= 0) (_ids[r.track.stops[i]], _time(times[i])),
        ]),
      );
    }
    final last = rides.last, end = last.track.stops[last.alight];
    final link = egress[end]!, arrival = last.track.trips[last.trip][last.alight];
    if (link.parts case final parts?) {
      _addParts(legs, parts, arrival, firstStop: _ids[end]);
    } else {
      walk(arrival, link.seconds, a: end);
    }
    return Itinerary(legs);
  }
}
