import 'dart:convert';
import 'dart:io';

import 'package:cochelinea/models.dart';
import 'package:cochelinea/sources/gtfs_realtime.dart';
import 'package:cochelinea/sources/gtfs_schedule.dart';
import 'package:flutter_test/flutter_test.dart';

import 'gtfs_sample.dart';

void main() {
  // Through JSON, as the app gets it.
  final catalog = GtfsCatalog(jsonDecode(jsonEncode(sampleGtfs().data)));
  final schedule = catalog.schedule;
  // 11 Jan 2027, 08:05 in Madrid (UTC+1).
  final now = DateTime.utc(2027, 1, 11, 7, 5);

  List<(String, bool)> departures(String stop, {DateTime? at, Map<String, TripDelay> live = const {}}) => [
    for (final d in schedule.departures(catalog, 'city:$stop', at ?? now, live))
      (d.time.toIso8601String().substring(8, 16), d.live),
  ];
  Map<String, TripDelay> live(String trip, TripDelay delay) => {GtfsRealtime.key(trip, '2027-01-11'): delay};

  group('timetable', () {
    test('upcoming departures with their line', () {
      expect(departures('b'), [('11T07:10', false), ('11T08:10', false), ('12T00:00', false)]);
      final d = schedule.departures(catalog, 'city:d', now, const {});
      expect(d, isEmpty, reason: 'nobody boards at the last stop');
      expect(schedule.departures(catalog, 'city:b', now, const {}).first.lineCode, '2');
    });

    test("after midnight, yesterday's night trip is still listed", () {
      expect(departures('b', at: DateTime.utc(2027, 1, 11, 23, 30)).first, ('12T00:00', false));
    });

    test('tells a day without timetable from a day without service', () {
      expect(schedule.tripsOn('city:2-0', '2027-01-11').trips, hasLength(4));
      expect(schedule.tripsOn('city:other-0', '2027-01-11').published, true);
      expect(schedule.tripsOn('city:2-0', '2027-01-13').published, false);
    });

    test('stop times go past 24:00', () {
      final (stop, time) = schedule.stopTimes('night', '2027-01-11').last;
      expect((stop, time), ('city:c', DateTime.utc(2027, 1, 12, 0, 10)));
    });

    test('a stop only variants serve still shows its line', () {
      expect(catalog.linesByStop['city:d'], {'city:2'});
      expect(catalog.stopsByRoute['city:2-0'], isNot(contains('city:d')));
    });
  });

  group('live', () {
    test('a delay carries over to the following stops', () {
      final delay = TripDelay(updates: [(sequence: 1, time: DateTime.utc(2027, 1, 11, 7, 6), delay: null)]);
      expect(departures('a', live: live('t1', delay)).first, ('11T07:06', true));
      expect(departures('b', live: live('t1', delay)).first, ('11T07:16', true));
    });

    test('stops before the first update keep the timetable', () {
      const delay = TripDelay(updates: [(sequence: 3, time: null, delay: Duration(minutes: 4))]);
      expect(departures('b', live: live('t1', delay)).first, ('11T07:10', false));
    });

    test('cancelled trips and skipped stops are left out', () {
      expect(departures('b', live: live('t1', const TripDelay(cancelled: true))).first.$1, '11T08:10');
      expect(departures('b', live: live('t1', const TripDelay(skipped: {2}))).first.$1, '11T08:10');
    });

    test('the update of another day does not apply', () {
      final other = {GtfsRealtime.key('t1', '2027-01-12'): const TripDelay(cancelled: true)};
      expect(departures('b', live: other).first.$1, '11T07:10');
    });
  });

  group('real AUVASA messages (24 Dec 2026)', () {
    final sent = DateTime.fromMillisecondsSinceEpoch(1798109006 * 1000, isUtc: true);

    test('trip updates', () {
      final bytes = File('test/fixtures/tripupdate.pb').readAsBytesSync();
      final trips = GtfsRealtime.tripUpdates(bytes, sent);
      expect(trips, hasLength(100));
      final first = trips[GtfsRealtime.key('L7A8_NCH_L7A1_7', '2026-12-24')]!.updates.first;
      expect(first.sequence, 12);
      expect(first.time, DateTime.fromMillisecondsSinceEpoch(1798109069 * 1000, isUtc: true));
      expect(GtfsRealtime.tripUpdates(bytes, sent.add(const Duration(minutes: 4))), isEmpty, reason: 'stale');
    });

    test('alerts', () {
      final alerts = GtfsRealtime.alerts(File('test/fixtures/alert.pb').readAsBytesSync(), sent, prefix: 'auvasa');
      expect(alerts, isNotEmpty);
      expect(alerts.first.title, 'Desvío línea 10');
      expect(alerts.first.lineIds, {'auvasa:10'});
      expect(alerts.first.stopIds, {'auvasa:462'});
    });
  });

  test('line codes sort by number', () {
    expect(['P13', '10', 'C1', '2', 'P2', '10A']..sort(compareCodes), ['2', '10', '10A', 'C1', 'P2', 'P13']);
  });
}
