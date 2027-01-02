import 'dart:convert';
import 'dart:io';

import 'package:cochelinea/models.dart';
import 'package:cochelinea/sources/gtfs_schedule.dart';
import 'package:cochelinea/sources/salamanca_source.dart';
import 'package:flutter_test/flutter_test.dart';

import 'gtfs_sample.dart';

void main() {
  // Line 2 to SOUTH stops at b at 08:10 and 09:10 in Madrid (UTC+1), and ends at c.
  final catalog = GtfsCatalog(jsonDecode(jsonEncode(sampleGtfs().data)));
  final now = DateTime.utc(2027, 1, 11, 7, 5);

  DateTime at(int hour, int minute) => DateTime.utc(2027, 1, 11, hour, minute);

  Arrival bus(DateTime planned, DateTime expected, {String line = '2', String direction = 'South'}) =>
      (line: line, direction: direction, planned: planned, expected: expected);

  List<(String, bool)> merge(List<Arrival> arrivals, {String stop = 'b', DateTime? when}) => [
    for (final Departure d in SalamancaSource.mergeArrivals(
      catalog,
      'city:$stop',
      catalog.schedule.departures(catalog, 'city:$stop', when ?? now, const {}, late: SalamancaSource.maxLate),
      arrivals,
      when ?? now,
    ))
      (d.time.toIso8601String().substring(11, 16), d.live),
  ];

  test('reads the real answer of the website (30 Dec 2026)', () {
    final json = jsonDecode(File('test/fixtures/salamanca_arrivals.json').readAsStringSync());
    final buses = SalamancaSource.parseArrivals(json);
    expect([for (final b in buses) b.line], ['1', '4', '3', '9', '4']);
    expect([for (final b in buses) b.direction], ['Buenos Aires', 'Cementerio', '', 'Zurguen', 'Cementerio']);
    expect(buses.first.planned, DateTime.utc(2026, 12, 30, 11, 33));
    expect(buses.first.expected, DateTime.utc(2026, 12, 30, 11, 38, 38, 955));
    expect(SalamancaSource.parseArrivals({'data': []}), isEmpty);
  });

  test('without live times the timetable is kept', () {
    expect(merge([]), [('07:10', false), ('08:10', false), ('00:00', false)]);
  });

  test('a bus replaces its own departure, and the others stay as planned', () {
    expect(merge([bus(at(8, 10), at(8, 12))]), [('07:10', false), ('08:12', true), ('00:00', false)]);
    expect(merge([bus(at(7, 12), at(7, 11), direction: '')]), [('07:11', true), ('08:10', false), ('00:00', false)]);
  });

  test('a late bus shows although its planned time has passed', () {
    expect(merge([bus(at(7, 10), at(7, 25))], when: at(7, 20)), [('07:25', true), ('08:10', false), ('00:00', false)]);
    expect(merge([], when: at(7, 20)), [('08:10', false), ('00:00', false)]);
  });

  test('after midnight, the new day is listed along with the late buses of the night', () {
    final night = DateTime.utc(2027, 1, 12, 0, 10);
    final late = bus(DateTime.utc(2027, 1, 12), DateTime.utc(2027, 1, 12, 0, 15));
    expect(merge([late], when: night).take(2), [('00:15', true), ('07:10', false)]);
  });

  test('a bus that passed early does not come back as planned', () {
    expect(merge([bus(at(7, 10), at(7, 3))]), [('08:10', false), ('00:00', false)]);
  });

  test('a bus out of the timetable shows with its route', () {
    expect(merge([bus(at(7, 40), at(7, 41))]), contains(('07:41', true)));
  });

  test('buses that end at the stop or have an unknown line or direction are left out', () {
    expect(merge([bus(at(7, 20), at(7, 20)), bus(at(7, 20), at(7, 20), direction: '')], stop: 'c'), isEmpty);
    final planned = merge([]);
    expect(merge([bus(at(7, 10), at(7, 11), line: '99')]), planned);
    expect(merge([bus(at(7, 10), at(7, 11), direction: 'North')]), planned);
  });
}
