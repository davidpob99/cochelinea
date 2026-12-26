import 'dart:convert';

import 'package:cochelinea/sources/gtfs_schedule.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/build_buscyl.dart';

/// Route r1: at 8:00 and 9:00 (Madrid) with the same template, and at 23:50 with another.
class _Api extends BuscylApi {
  Set<String> failing;
  bool noTimes;
  int times = 0;
  final asked = <String>[];
  _Api({this.failing = const {}, this.noTimes = false});

  @override
  Future<String> version() async => 'v1';
  @override
  Future<List> lines() async => [
    {'iIdLinea': 'l', 'iIdFlota': 'OP '},
    {'iIdLinea': 'orphan', 'iIdFlota': null},
  ];
  @override
  Future<List> routes() async => [
    for (var i = 1; i <= 100; i++) {'iIdLineaTrayecto': 'r$i', 'iIdLinea': 'l'},
    {'iIdLineaTrayecto': 'x', 'iIdLinea': 'orphan'},
  ];

  @override
  Future<List> trips(String operatorId, String routeId, String date) async {
    asked.add('$operatorId $routeId $date');
    if (failing.contains(routeId)) throw Exception('HTTP 500');
    if (routeId != 'r1') return [];
    final midnight = DateTime.fromMillisecondsSinceEpoch(dayStart(date) * 1000, isUtc: true);
    Map trip(String id, String template, int minutes, int lasts) => {
      'iIdExpedicion': '$id-$date',
      'iIdPlantilla': template,
      'dtHora': midnight.add(Duration(minutes: minutes)).toIso8601String(),
      'dtHoraLlegada': midnight.add(Duration(minutes: minutes + lasts)).toIso8601String(),
    };
    return [trip('a', 't1', 480, 20), trip('b', 't1', 540, 20), trip('night', 't2', 1430, 30)];
  }

  @override
  Future<List> passingTimes(String operatorId, String tripId, String date) async {
    times++;
    if (noTimes && tripId.startsWith('night')) throw const NoPassingTimes();
    final midnight = DateTime.fromMillisecondsSinceEpoch(dayStart(date) * 1000, isUtc: true);
    final (start, lasts) = tripId.startsWith('night') ? (1430, 30) : (tripId.startsWith('a') ? 480 : 540, 20);
    return [
      {'iIdParada': 's2', 'iOrden': 1, 'dtHora': midnight.add(Duration(minutes: start + lasts)).toIso8601String()},
      {'iIdParada': 's1', 'iOrden': 0, 'dtHora': midnight.add(Duration(minutes: start)).toIso8601String()},
    ];
  }
}

void main() {
  final now = DateTime.utc(2027, 3, 26, 11); // Clocks change on the 28th.
  Future<void> run(_Api api, Map<String, dynamic> state, {int days = 1, DateTime? at}) =>
      collect(api, state, now: at ?? now, maxDays: days, onDay: () {});
  GtfsSchedule read(Map<String, dynamic> state) =>
      GtfsSchedule(jsonDecode(jsonEncode(buildData(jsonDecode(jsonEncode(state)))))['schedule']);

  test('the app reads the result', () async {
    final api = _Api(), state = newState();
    await run(api, state);
    expect(api.times, 3);
    expect(api.asked, hasLength(100), reason: 'a route without operator cannot be asked for');
    final schedule = read(state);
    final trips = schedule.tripsOn('r1', '2027-03-26').trips;
    expect(
      [for (final t in trips) t.departure],
      [DateTime.utc(2027, 3, 26, 7), DateTime.utc(2027, 3, 26, 8), DateTime.utc(2027, 3, 26, 22, 50)],
    );
    expect(schedule.stopTimes(trips.last.id, '2027-03-26').last, ('s2', DateTime.utc(2027, 3, 26, 23, 20)));
  });

  test('the same trip on several days is stored once, also across the clock change', () async {
    final state = newState();
    await run(_Api(), state, days: 3);
    final data = buildData(state)['schedule'];
    expect(data['days'].keys, ['2027-03-26', '2027-03-27', '2027-03-28']);
    expect(data['trips'], hasLength(3));
    expect(read(state).tripsOn('r1', '2027-03-28').trips.first.departure, DateTime.utc(2027, 3, 28, 6));
  });

  test('goes on where it stopped and forgets the past', () async {
    final api = _Api(), state = newState();
    await run(api, state, days: 2);
    api.asked.clear();
    await run(api, state, at: now.add(const Duration(days: 2)));
    expect(api.asked.first, 'OP r1 2027-03-28');
    expect(state['days'].keys, ['2027-03-27', '2027-03-28'], reason: "yesterday's night trips still run");
    expect(api.times, 3, reason: 'the same trips were known from other days');
  });

  test('a day is collected again when it is old', () async {
    final state = newState();
    await run(_Api(), state, days: 31);
    expect(pendingDays(state['days'], 'v1', now), isEmpty);
    expect(pendingDays(state['days'], 'v2', now), hasLength(31));
    expect(pendingDays(state['days'], 'v1', now.add(const Duration(days: 8))).take(8).last, '2027-05-03');
  });

  test('a route that fails keeps what was known and is asked for again', () async {
    final state = newState();
    await run(_Api(), state, days: 31);
    state['days']['2027-03-26']['version'] = 'old';
    await run(_Api(failing: {'r1'}), state);
    expect(state['days']['2027-03-26']['failed'], ['r1']);
    expect(read(state).tripsOn('r1', '2027-03-26').trips, hasLength(3));
    expect(pendingDays(state['days'], 'v1', now), ['2027-03-26']);
  });

  test('a trip without times at its stops is left out, and it is not a failure', () async {
    final state = newState();
    await run(_Api(noTimes: true), state);
    expect(state['days']['2027-03-26']['failed'], isEmpty);
    expect(read(state).tripsOn('r1', '2027-03-26').trips, hasLength(2));
  });

  test('a day with too many failures is not stored', () async {
    final state = newState();
    await expectLater(run(_Api(failing: {'r1', 'r2', 'r3'}), state), throwsException);
    await expectLater(run(_Api(failing: {for (var i = 1; i <= 100; i++) 'r$i'}), state), throwsException);
    expect(state['days'], isEmpty);
  });
}
