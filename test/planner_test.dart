import 'package:cochelinea/planner/planner.dart';
import 'package:cochelinea/sources/gtfs_schedule.dart';
import 'package:flutter_test/flutter_test.dart';

/// One line per call: stops and minutes, and the times (minutes of the day) it starts.
typedef Bus = ({String id, List<String> stops, List<int> minutes, List<int> starts});

final day0 = DateTime.utc(2027, 1, 11);

GtfsSchedule schedule(List<Bus> buses, {List<String> dates = const ['2027-01-11']}) => GtfsSchedule({
  'days': {for (final d in dates) d: DateTime.parse('${d}T00:00:00Z').millisecondsSinceEpoch ~/ 1000},
  'services': {
    for (final d in dates) d: [0],
  },
  'patterns': [
    for (final b in buses)
      {
        'route': b.id,
        'headsign': null,
        'stops': b.stops,
        'seqs': [for (var i = 0; i < b.stops.length; i++) i],
      },
  ],
  'profiles': [
    for (final (i, b) in buses.indexed)
      [
        i,
        [for (final m in b.minutes) m * 60],
      ],
  ],
  'trips': [
    for (final (i, b) in buses.indexed)
      for (final s in b.starts) ['${b.id}-$s', 0, i, s * 60],
  ],
});

/// About 1.1 km between consecutive hundredths of a degree.
final places = <String, Point>{
  'village': (lat: 41.00, lon: -4.00),
  'mid': (lat: 41.10, lon: -4.00),
  'station': (lat: 41.20, lon: -4.00),
  'city:station': (lat: 41.202, lon: -4.00), // 220 m from the station
  'city:centre': (lat: 41.25, lon: -4.00),
  'city:hospital': (lat: 41.30, lon: -4.00),
};

void main() {
  DateTime at(int h, [int m = 0]) => day0.add(Duration(hours: h, minutes: m));
  List<Itinerary> plan(List<GtfsSchedule> s, String from, String to, DateTime when) =>
      Network(s, (id) => places[id], day0).plan(places[from]!, places[to]!, when);
  String clock(DateTime t) => t.toIso8601String().substring(8, 16);
  List<String> summary(List<Itinerary> found) => [
    for (final i in found) '${clock(i.start)} ${clock(i.end)} ${[for (final r in i.rides) r.routeId].join('+')}',
  ];

  final metro = schedule([
    (id: 'M', stops: ['village', 'mid', 'station'], minutes: [0, 15, 30], starts: [480, 600]),
  ]);
  final urban = schedule([
    (
      id: 'city:U',
      stops: ['city:station', 'city:centre', 'city:hospital'],
      minutes: [0, 10, 20],
      starts: [500, 520, 640],
    ),
  ]);

  test('direct trips, by departure, with the stops in between', () {
    final found = plan([metro], 'village', 'station', at(7));
    expect(summary(found), ['11T08:00 11T08:30 M', '11T10:00 11T10:30 M']);
    expect([for (final (s, _) in found.first.rides.first.stops) s], ['village', 'mid', 'station']);
  });

  test('changes on foot between two sources', () {
    final found = plan([metro, urban], 'village', 'city:hospital', at(7));
    expect(summary(found), ['11T08:00 11T09:00 M+city:U', '11T10:00 11T11:00 M+city:U']);
    final legs = found.first.legs;
    expect(legs, [isA<RideLeg>(), isA<WalkLeg>(), isA<RideLeg>()]);
    final walk = legs[1] as WalkLeg;
    expect((walk.fromStop, walk.toStop), ('station', 'city:station'));
    expect(walk.distance, closeTo(289, 5));
  });

  test('a connection too tight to make is not offered', () {
    // Arrives 8:30; the walk takes almost 4 min and changing 2 more.
    final tight = schedule([
      (id: 'city:U', stops: ['city:station', 'city:hospital'], minutes: [0, 20], starts: [515, 545]),
    ]);
    expect(summary(plan([metro, tight], 'village', 'city:hospital', at(7))).first, '11T08:00 11T09:25 M+city:U');
  });

  test("after midnight, yesterday's night trip counts", () {
    final night = schedule(
      [
        (id: 'N', stops: ['village', 'station'], minutes: [0, 30], starts: [1450]),
      ],
      dates: ['2027-01-10'],
    );
    expect(summary(plan([night], 'village', 'station', at(0, 5))), ['11T00:10 11T00:40 N']);
    expect(plan([night], 'village', 'station', at(0, 11)), isEmpty);
  });

  test('late in the day, the next morning is offered', () {
    final daily = schedule(
      [
        (id: 'M', stops: ['village', 'station'], minutes: [0, 30], starts: [480]),
      ],
      dates: ['2027-01-11', '2027-01-12'],
    );
    expect(summary(plan([daily], 'village', 'station', at(20))), ['12T08:00 12T08:30 M']);
  });

  test('an express that overtakes is found', () {
    final s = schedule([
      (id: 'X', stops: ['village', 'station'], minutes: [0, 60], starts: [480]),
      (id: 'X', stops: ['village', 'station'], minutes: [0, 20], starts: [490]),
    ]);
    expect(summary(plan([s], 'village', 'station', at(7))), ['11T08:10 11T08:30 X']);
  });

  test('a slower direct trip stays next to a faster one with a change', () {
    final s = schedule([
      (id: 'A', stops: ['village', 'mid'], minutes: [0, 10], starts: [480]),
      (id: 'B', stops: ['mid', 'station'], minutes: [0, 10], starts: [495]),
      (id: 'D', stops: ['village', 'station'], minutes: [0, 60], starts: [480]),
    ]);
    expect(summary(plan([s], 'village', 'station', at(7))), ['11T08:00 11T08:25 A+B', '11T08:00 11T09:00 D']);
  });

  test('misplaced stops are skipped, and trips with impossible times left out', () {
    // 11 km between consecutive stops, one of them placed 300 km away.
    final line = [for (var i = 0; i < 6; i++) (lat: 41 + i / 10, lon: -4.0)];
    final far = [...line]..[2] = (lat: 44.0, lon: -4.0);
    final times = [for (var i = 0; i < 6; i++) i * 600];
    expect(credibleStops(line, times), [0, 1, 2, 3, 4, 5]);
    expect(credibleStops(far, times), [0, 1, 3, 4, 5]);
    expect(credibleStops(line, [for (var i = 0; i < 6; i++) i * 60]), isEmpty);
    expect(credibleStops([null, ...line.skip(1)], times), [1, 2, 3, 4, 5]);
  });

  test('trains can go faster than a bus', () {
    // 167 km in 50 min.
    const far = [(lat: 41.0, lon: -4.0), (lat: 42.5, lon: -4.0)];
    expect(credibleStops(far, [0, 3000]), isEmpty);
    expect(credibleStops(far, [0, 3000], maxSpeed: 270), [0, 1]);
  });

  test('nobody boards or gets off where the timetable does not allow it', () {
    GtfsSchedule only(Map<String, List<int>> limits) => GtfsSchedule({
      'days': {'2027-01-11': day0.millisecondsSinceEpoch ~/ 1000},
      'services': {
        '2027-01-11': [0],
      },
      'patterns': [
        {
          'route': 'T',
          'stops': ['village', 'mid', 'station'],
          'seqs': [0, 1, 2],
          ...limits,
        },
      ],
      'profiles': [
        [
          0,
          [0, 900, 1800],
        ],
      ],
      'trips': [
        ['t', 0, 0, 480 * 60],
      ],
    });
    final free = only({}),
        noBoard = only({
          'no_board': [1],
        }),
        noAlight = only({
          'no_alight': [1],
        });
    expect(plan([free], 'mid', 'station', at(7)), hasLength(1));
    expect(plan([noBoard], 'mid', 'station', at(7)), isEmpty);
    expect(plan([noBoard], 'village', 'mid', at(7)), hasLength(1));
    expect(plan([noAlight], 'village', 'mid', at(7)), isEmpty);
    expect(plan([noAlight], 'village', 'station', at(7)), hasLength(1));
  });

  test('suspended routes and nights at a station are left out', () {
    final s = schedule([
      (id: 'A', stops: ['village', 'mid'], minutes: [0, 10], starts: [480]),
      (id: 'B', stops: ['mid', 'station'], minutes: [0, 10], starts: [900]),
      (id: 'D', stops: ['village', 'station'], minutes: [0, 60], starts: [600]),
    ]);
    expect(summary(plan([s], 'village', 'station', at(7))), ['11T10:00 11T11:00 D']);
    final network = Network([s], (id) => places[id], day0, suspendedRoutes: {'D'});
    expect(network.plan(places['village']!, places['station']!, at(7)), isEmpty);
  });

  group('bikes', () {
    PlannerStation station(String id, Point p, {bool canTake = true, bool canReturn = true}) =>
        (id: id, point: p, canTake: canTake, canReturn: canReturn);
    // A city 4.4 km wide with a bus stop at one end, too far to walk to from the other.
    const home = (lat: 41.24, lon: -4.0), end = (lat: 41.20, lon: -4.0);
    final here = station('b:home', (lat: 41.241, lon: -4.0)), there = station('b:end', (lat: 41.201, lon: -4.0));
    final out = schedule([
      (id: 'M', stops: ['station', 'village'], minutes: [0, 30], starts: [480]),
    ]);
    final back = schedule([
      (id: 'M', stops: ['village', 'station'], minutes: [0, 30], starts: [480]),
    ]);
    List<Itinerary> go(GtfsSchedule s, Point a, Point b, List<PlannerStation> stations) =>
        Network([s], (id) => places[id], day0).plan(a, b, at(7), stations: stations);
    List<Type> kinds(Itinerary i) => [for (final l in i.legs) l.runtimeType];

    test('across the city, walking to the stations', () {
      final only = go(out, home, end, [here, there]).single;
      expect(kinds(only), [WalkLeg, BikeLeg, WalkLeg]);
      expect((only.legs.first as WalkLeg).toStation, 'b:home');
      expect(only.duration.inMinutes, inInclusiveRange(28, 34));
    });

    test('not from a station without bikes nor to one without docks', () {
      expect(go(out, home, end, [station('b:home', here.point, canTake: false), there]), isEmpty);
      expect(go(out, home, end, [here, station('b:end', there.point, canReturn: false)]), isEmpty);
    });

    test('not to save a couple of minutes', () {
      // 800 m: 13 min on foot, some 9 by bike.
      final found = go(
        out,
        end,
        (lat: 41.207, lon: -4.0),
        [station('b:1', (lat: 41.201, lon: -4.0)), station('b:2', (lat: 41.206, lon: -4.0))],
      );
      expect(kinds(found.single), [WalkLeg]);
    });

    test('to the first bus, in time for it', () {
      expect(go(out, home, places['village']!, const []), isEmpty);
      final found = go(out, home, places['village']!, [here, there]).single;
      expect(kinds(found), [WalkLeg, BikeLeg, WalkLeg, RideLeg]);
      expect(found.legs[2].end, at(8));
      expect((found.legs[2] as WalkLeg).toStop, 'station');
      expect(found.changes, 1);
    });

    test('from the last bus', () {
      final found = go(back, places['village']!, home, [here, there]).single;
      expect(kinds(found), [RideLeg, WalkLeg, BikeLeg, WalkLeg]);
      expect(found.legs[1].start, at(8, 30));
      expect((found.legs[1] as WalkLeg).toStation, 'b:end');
    });

    test('the ways without a bike stay the same', () {
      final without = go(metro, places['village']!, places['station']!, const []);
      final all = go(metro, places['village']!, places['station']!, [here, there]);
      expect(summary(all), summary(without));
    });
  });

  test('going the other way is not a route', () {
    expect(plan([metro], 'station', 'village', at(7)), isEmpty);
  });

  test('near places can be walked to, and slower buses are left out', () {
    final slow = schedule([
      (id: 'S', stops: ['station', 'mid', 'city:station'], minutes: [0, 30, 60], starts: [480]),
    ]);
    final found = plan([slow], 'station', 'city:station', at(8));
    expect(found.single.legs.single, isA<WalkLeg>());
  });

  test('tells places without stops around', () {
    final network = Network([metro], (id) => places[id], day0);
    expect(network.hasStopsNear((lat: 41.005, lon: -4.0)), true);
    expect(network.hasStopsNear((lat: 45.0, lon: 2.0)), false);
  });
}
