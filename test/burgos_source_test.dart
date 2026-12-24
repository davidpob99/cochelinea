import 'dart:convert';
import 'dart:io';

import 'package:cochelinea/models.dart';
import 'package:cochelinea/sources/burgos_source.dart';
import 'package:cochelinea/sources/gtfs_schedule.dart';
import 'package:flutter_test/flutter_test.dart';

import 'gtfs_sample.dart';

void main() {
  // Line 2 to SOUTH stops at b at 08:10 and 09:10 in Madrid (UTC+1).
  final catalog = GtfsCatalog(jsonDecode(jsonEncode(sampleGtfs().data)));
  final now = DateTime.utc(2027, 1, 11, 7, 5);

  Estimate bus(int hour, int minute, {String line = '2', String destination = 'South'}) =>
      (line: line, destination: destination, vehicle: '1', time: DateTime.utc(2027, 1, 11, hour, minute));

  List<(String, bool)> merge(List<Estimate> estimates, {String stop = 'b', DateTime? at, List<Departure>? scheduled}) =>
      [
        for (final d in BurgosSource.mergeEstimates(
          catalog,
          'city:$stop',
          scheduled ?? catalog.schedule.departures(catalog, 'city:$stop', at ?? now, const {}),
          estimates,
          at ?? now,
        ))
          (d.time.toIso8601String().substring(11, 16), d.live),
      ];

  test('reads the real answer of the website without its repeated buses (24 Dec 2026)', () {
    final json = jsonDecode(File('test/fixtures/burgos_estimations.json').readAsStringSync());
    final buses = BurgosSource.parseEstimates(json, now);
    expect([for (final b in buses) b.vehicle], ['212', '214', '191', '221', '218', '219', '227']);
    expect(buses.first.line, '18');
    expect(buses.first.destination, 'Fuentecillas');
    expect(buses.first.time, now.add(const Duration(seconds: 51)));
  });

  test('without estimates the timetable is kept', () {
    expect(BurgosSource.parseEstimates(jsonDecode('[{"nodoId":"1","routeEstimationByNode":[]}]'), now), isEmpty);
    expect(merge([]), [('07:10', false), ('08:10', false), ('00:00', false)]);
  });

  test('an estimate takes the place of the closest planned departure', () {
    expect(merge([bus(7, 13)]), [('07:13', true), ('08:10', false), ('00:00', false)]);
  });

  test('planned departures before the last live bus are left out', () {
    expect(merge([bus(8, 12)]), [('08:12', true), ('00:00', false)]);
  });

  test('a late bus is not taken for the next one', () {
    Departure planned(int h, int m) =>
        Departure(lineCode: '2', headsign: 'SOUTH', time: DateTime.utc(2027, 1, 11, h, m));
    final late = [planned(7, 0), planned(7, 18)];
    expect(merge([bus(7, 8)], scheduled: late), [('07:08', true), ('07:18', false)]);
    expect(merge([], scheduled: late), [('07:18', false)], reason: 'already gone');
  });

  test('an estimate far from the timetable still shows, with its route', () {
    final d = BurgosSource.mergeEstimates(catalog, 'city:b', const [], [bus(7, 40)], now).single;
    expect((d.routeId, d.lineId, d.live), ('city:2-0', 'city:2', true));
  });

  test('buses that end at the stop or have an unknown line are left out', () {
    expect(merge([bus(7, 20)], stop: 'c'), isEmpty);
    expect(merge([bus(7, 6, line: '99')]), [('07:10', false), ('08:10', false), ('00:00', false)]);
  });
}
