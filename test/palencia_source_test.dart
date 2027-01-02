import 'dart:convert';
import 'dart:io';

import 'package:cochelinea/models.dart';
import 'package:cochelinea/sources/gtfs_schedule.dart';
import 'package:cochelinea/sources/palencia_source.dart';
import 'package:flutter_test/flutter_test.dart';

import 'gtfs_sample.dart';

void main() {
  // Line 2 to SOUTH stops at b at 08:10 and 09:10 in Madrid (UTC+1), and ends at c.
  final catalog = GtfsCatalog(jsonDecode(jsonEncode(sampleGtfs().data)));
  final now = DateTime.utc(2027, 1, 11, 7, 5);

  DateTime at(int hour, int minute) => DateTime.utc(2027, 1, 11, hour, minute);

  Arrival bus(DateTime planned, DateTime expected, {String line = '2', String direction = '0', String last = '12'}) =>
      (line: line, direction: direction, lastStop: last, vehicle: '1', planned: planned, expected: expected);

  List<(String, bool)> merge(List<Arrival> arrivals, {String stop = 'b', DateTime? when}) => [
    for (final Departure d in PalenciaSource.mergeArrivals(
      catalog,
      'city:$stop',
      catalog.schedule.departures(catalog, 'city:$stop', when ?? now, const {}, late: PalenciaSource.maxLate),
      arrivals,
      when ?? now,
    ))
      (d.time.toIso8601String().substring(11, 16), d.live),
  ];

  test('reads the real SIRI answer of PALBUS, sorted by its live time (2 Jan 2027)', () {
    final buses = PalenciaSource.parseArrivals(File('test/fixtures/palencia_monitoring.xml').readAsStringSync());
    expect([for (final b in buses) b.line], ['2', '5', '2']);
    expect([for (final b in buses) b.vehicle], ['10458', '3324', '10459']);
    expect([for (final b in buses) (b.direction, b.lastStop)], [('0', '56'), ('0', '35'), ('0', '56')]);
    // The planned time has no zone: it is the local wall clock. The live one carries an offset.
    expect(buses.first.planned, DateTime(2027, 1, 2, 13, 27));
    expect(buses.first.expected.toUtc(), DateTime.utc(2027, 1, 2, 12, 25, 52));
    expect(PalenciaSource.parseArrivals('<x></x>'), isEmpty);
  });

  test('without live times the timetable is kept', () {
    expect(merge([]), [('07:10', false), ('08:10', false), ('00:00', false)]);
  });

  test('a bus replaces its own departure, and the others stay as planned', () {
    expect(merge([bus(at(8, 10), at(8, 12))]), [('07:10', false), ('08:12', true), ('00:00', false)]);
  });

  test('a late bus shows although its planned time has passed', () {
    expect(merge([bus(at(7, 10), at(7, 25))], when: at(7, 20)), [('07:25', true), ('08:10', false), ('00:00', false)]);
    expect(merge([], when: at(7, 20)), [('08:10', false), ('00:00', false)]);
  });

  test('a bus that passed early does not come back as planned', () {
    expect(merge([bus(at(7, 10), at(7, 3))]), [('08:10', false), ('00:00', false)]);
  });

  test('a bus out of the timetable shows with its route', () {
    expect(merge([bus(at(7, 40), at(7, 41))]), contains(('07:41', true)));
  });

  test('after midnight, the new day is listed along with the late buses of the night', () {
    final night = DateTime.utc(2027, 1, 12, 0, 10);
    final late = bus(DateTime.utc(2027, 1, 12), DateTime.utc(2027, 1, 12, 0, 15));
    expect(merge([late], when: night).take(2), [('00:15', true), ('07:10', false)]);
  });

  test('a bus that ends at the stop is not taken for the one that leaves from there', () {
    // Like the ends of every line: one arrives in direction 1 before it leaves in 0.
    final arriving = bus(at(7, 58), at(7, 55), direction: '1', last: '11');
    expect(merge([arriving]), merge([]));
    expect(merge([bus(at(7, 10), at(7, 11), last: '11')]), merge([]));
  });

  test('a bus in the other direction does not replace a departure', () {
    expect(merge([bus(at(7, 12), at(7, 14), direction: '1', last: '10')]), merge([]));
  });

  test('buses that end at the stop or have an unknown line are left out', () {
    expect(merge([bus(at(7, 20), at(7, 20))], stop: 'c'), isEmpty);
    expect(merge([bus(at(7, 10), at(7, 11), line: '99')]), merge([]));
  });
}
