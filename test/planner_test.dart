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
