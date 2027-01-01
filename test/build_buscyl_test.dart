import 'dart:convert';
import 'dart:math';

import 'package:cochelinea/buscyl.dart';
import 'package:cochelinea/sources/gtfs_schedule.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/build_buscyl.dart';

/// Route r1: at 8:00 and 9:00 (Madrid) with the same template, and at 23:50 with another.
class _Api extends BuscylApi {
  Set<String> failing;
  bool noTimes, refusing;
  int count;
  int times = 0;
  final asked = <String>[];
  _Api({this.failing = const {}, this.noTimes = false, this.refusing = false, this.count = 100});

  @override
  Future<List> lines() async => [
    {'iIdLinea': 'l', 'iIdFlota': 'OP '},
    {'iIdLinea': 'orphan', 'iIdFlota': null},
  ];
  @override
  Future<List> routes() async => [
    for (var i = 1; i <= count; i++) {'iIdLineaTrayecto': 'r$i', 'iIdLinea': 'l'},
    {'iIdLineaTrayecto': 'x', 'iIdLinea': 'orphan'},
  ];

  @override
  Future<Map<String, List>> places() async => {
    'stops': ['s1', 's2'],
  };

  @override
  Future<List> trips(String operatorId, String routeId, String date) async {
    asked.add('$operatorId $routeId $date');
    if (refusing) throw const BuscylException(403);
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

  test('a date is checked 30, 23, 16, 9 and 2 days before, or later if that day was missed', () {
    Check due(String today, {required String checked, required String full}) =>
        checkDue({'checked': checked, 'full': full}, '2027-03-31', today);
    expect(checkDue(null, '2027-03-31', '2027-03-20'), Check.full);
    // 30 days before is March 1st; 23, the 8th; 16, the 15th; 9, the 22nd; 2, the 29th.
    expect(due('2027-03-07', checked: '2027-03-01', full: '2027-03-01'), Check.none);
    expect(due('2027-03-08', checked: '2027-03-01', full: '2027-03-01'), Check.known);
    expect(due('2027-03-12', checked: '2027-03-01', full: '2027-03-01'), Check.known);
    expect(due('2027-03-12', checked: '2027-03-08', full: '2027-03-01'), Check.none);
    expect(due('2027-03-22', checked: '2027-03-15', full: '2027-03-01'), Check.full);
    expect(due('2027-03-31', checked: '2027-03-22', full: '2027-03-22'), Check.known);
    expect(due('2027-03-31', checked: '2027-03-29', full: '2027-03-22'), Check.none);
    expect(
      due('2027-03-31', checked: '2027-03-15', full: '2027-03-01'),
      Check.full,
      reason: 'both were missed',
    );
  });

  test('a route that fails keeps what was known, and only it is asked for again', () async {
    final state = newState();
    await run(_Api(), state);
    state['days']['2027-03-26']['owed'] = ['r1', 'r2'];
    await run(_Api(failing: {'r1'}), state);
    expect(state['days']['2027-03-26']['owed'], ['r1']);
    expect(read(state).tripsOn('r1', '2027-03-26').trips, hasLength(3));
    final api = _Api();
    await run(api, state);
    expect(api.asked, ['OP r1 2027-03-26']);
    expect(state['days']['2027-03-26']['owed'], isEmpty);
  });

  test('a trip without times at its stops is left out, and it is not a failure', () async {
    final state = newState();
    await run(_Api(noTimes: true), state);
    expect(state['days']['2027-03-26']['owed'], isEmpty);
    expect(read(state).tripsOn('r1', '2027-03-26').trips, hasLength(2));
  });

  test('a day with too many failures is not stored', () async {
    final state = newState();
    await expectLater(run(_Api(failing: {'r1', 'r2', 'r3'}), state), throwsException);
    await expectLater(run(_Api(failing: {for (var i = 1; i <= 100; i++) 'r$i'}), state), throwsException);
    expect(state['days'], isEmpty);
  });

  test('Buscyl refusing the requests stops the run and keeps what it had', () async {
    final state = newState();
    await run(_Api(), state);
    final trips = state['days']['2027-03-26']['trips'];
    state['days']['2027-03-26']['full'] = '2027-01-01';
    final api = _Api(refusing: true);
    await expectLater(run(api, state, days: 31), throwsA(isA<Stop>()));
    expect(api.asked.length, lessThan(10), reason: 'only what was already on its way');
    expect(state['days'].keys, ['2027-03-26']);
    expect(state['days']['2027-03-26']['trips'], trips);
    expect(state['days']['2027-03-26']['owed'], hasLength(100));
  });

  test('a catalog cut short does not delete the timetables', () async {
    final state = newState();
    await run(_Api(), state);
    await expectLater(run(_Api(count: 50), state), throwsFormatException);
    expect(state['days']['2027-03-26']['trips'], hasLength(3));
  });

  test('the catalog is written only when its content changes', () async {
    final state = newState(), written = <Map>[];
    Future<void> go(_Api api) => collect(api, state, now: now, maxDays: 1, onDay: () {}, onCatalog: written.add);
    await go(_Api());
    await go(_Api());
    expect(written, hasLength(1));
    expect(written.single.keys, ['lines', 'routes', 'stops']);
    await go(_Api(count: 101));
    expect(written, hasLength(2));
  });

  test('what the previous version collected is still good', () async {
    final state = upgrade({
      'days': {
        '2027-03-26': {
          'fetched': '2027-03-25T23:30:00.000Z',
          'version': 'v',
          'failed': ['r2'],
          'trips': [
            ['r1', 't1|1200|28800', 28800],
          ],
        },
      },
      'templates': {
        't1|1200|28800': {
          'version': 'v',
          'stops': ['s1', 's2'],
          'offsets': [0, 1200],
        },
      },
    });
    expect(state['days']['2027-03-26'], {
      'checked': '2027-03-26',
      'full': '2027-03-26',
      'owed': ['r2'],
      'trips': [
        ['r1', 't1|1200|28800', 28800],
      ],
    });
    expect(state['templates'].values.single['fetched'], '2027-03-26');
  });

  test('the gate counts the requests of a day and closes when there are none left', () async {
    final state = newState();
    Gate gate(String day) => Gate(state, day, maxRequests: 2, rate: 1000);
    await gate('2027-03-26').pass();
    final same = gate('2027-03-26');
    await same.pass();
    await expectLater(same.pass(), throwsA(isA<OutOfRequests>()));
    await gate('2027-03-27').pass();
    expect(state['requests'], {'date': '2027-03-27', 'count': 1});
  });

  group('night after night', () {
    late _Network network;
    late Map<String, dynamic> state;
    setUp(() {
      network = _Network();
      state = newState();
    });
    Future<void> night(int n) => collect(
      network,
      state,
      now: now.add(Duration(days: n)),
      onDay: () {},
      random: Random(n),
    );

    /// What the collected timetable lacks or has wrong on a date.
    Set<String> wrong(String date) {
      final trips = {for (final t in state['days'][date]['trips']) t[0]};
      final real = network.running(date);
      return {...trips.difference(real), ...real.difference(trips)}.cast<String>();
    }

    test('asks for far fewer, and no date with service goes over a week unchecked', () async {
      await night(0);
      var total = 0;
      for (var n = 1; n <= 35; n++) {
        network.asked.clear();
        await night(n);
        total += network.asked.length;
        final today = localDay(now.add(Duration(days: n)));
        for (var i = 0; i <= horizon; i++) {
          final date = addDays(today, i);
          expect(DateTime.parse(today).difference(DateTime.parse(state['days'][date]['checked'])).inDays, lessThan(8));
          expect(wrong(date), isEmpty);
        }
      }
      // Per night: 2 dates whole and 3 with the 30 % that runs, out of 200 routes, and the audit.
      expect(total / 35, inInclusiveRange(2 * 200 + 3 * 60, 2 * 200 + 3 * 60 + 15));
      expect(warnings(state, now.add(const Duration(days: 35))), isEmpty);
    });

    test('a service moved to other days is found on all of them', () async {
      await night(0);
      // r0 ran every day; now, r199 takes the place of r0 on even days, and on odd ones nobody.
      network.moved = true;
      for (var n = 1; n <= 7; n++) {
        await night(n);
      }
      final today = localDay(now.add(const Duration(days: 7)));
      for (var i = 0; i <= horizon; i++) {
        expect(wrong(addDays(today, i)), isNot(contains('r0')));
      }
    });

    test('a change on one date asks for the route on the dates it did not run', () async {
      network.onlyEven = true; // r0 runs on even days.
      await night(0);
      network
        ..onlyEven = false
        ..onlyOdd = true;
      await night(1); // The first check finds it, whatever the date, and looks at all the others.
      await night(2);
      final today = localDay(now.add(const Duration(days: 2)));
      final missing = [
        for (var i = 0; i <= horizon; i++)
          if (network.running(addDays(today, i)).contains('r0') && wrong(addDays(today, i)).contains('r0')) i,
      ];
      expect(missing, isEmpty);
    });

    test('goes on the next night when it runs out of requests, the closest dates first', () async {
      await night(0);
      final later = now.add(const Duration(days: 5));
      var left = 450;
      network.onAsk = () {
        if (left-- <= 0) throw const OutOfRequests();
      };
      await expectLater(
        collect(network, state, now: later, onDay: () {}, requestsLeft: () => left),
        throwsA(isA<OutOfRequests>()),
      );
      final today = localDay(later);
      expect(state['days'][addDays(today, 2)]['checked'], today);
      expect((state['days'] as Map).containsKey(addDays(today, horizon)), isFalse);
      network.onAsk = null;
      await collect(network, state, now: later, onDay: () {});
      for (var i = 0; i <= horizon; i++) {
        expect(state['days'][addDays(today, i)]['owed'], isEmpty);
        expect(wrong(addDays(today, i)), isEmpty);
      }
    });
  });
}

/// 200 routes with a trip a day: 30 % of them run.
class _Network extends BuscylApi {
  bool moved = false, onlyEven = false, onlyOdd = false;
  void Function()? onAsk;
  final asked = <String>[];

  Set<String> running(String date) {
    final even = int.parse(date.substring(8)).isEven;
    return {
      if (!moved && !(onlyEven && !even) && !(onlyOdd && even)) 'r0',
      for (var i = 1; i < 60; i++) 'r$i',
      if (moved && even) 'r199',
    };
  }

  @override
  Future<List> lines() async => [
    {'iIdLinea': 'l', 'iIdFlota': 'OP'},
  ];
  @override
  Future<List> routes() async => [
    for (var i = 0; i < 200; i++) {'iIdLineaTrayecto': 'r$i', 'iIdLinea': 'l'},
  ];
  @override
  Future<List> trips(String operatorId, String routeId, String date) async {
    onAsk?.call();
    asked.add('$routeId $date');
    final start = DateTime.fromMillisecondsSinceEpoch(dayStart(date) * 1000 + 8 * 3600 * 1000, isUtc: true);
    return [
      if (running(date).contains(routeId))
        {'iIdExpedicion': '$routeId-$date', 'iIdPlantilla': routeId, 'dtHora': start.toIso8601String()},
    ];
  }

  @override
  Future<List> passingTimes(String operatorId, String tripId, String date) async {
    final start = DateTime.fromMillisecondsSinceEpoch(dayStart(date) * 1000 + 8 * 3600 * 1000, isUtc: true);
    return [
      for (var i = 0; i < 2; i++)
        {'iIdParada': 's$i', 'iOrden': i, 'dtHora': start.add(Duration(minutes: 10 * i)).toIso8601String()},
    ];
  }
}
