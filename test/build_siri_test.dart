import 'package:cochelinea/sources/gtfs_schedule.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/build_siri.dart';

/// PALBUS' answers, as its service writes them but with only what is read.
String direction(String ref, List<(String, String)> stops) =>
    '<Direction><DirectionRef>$ref</DirectionRef><DirectionName>x</DirectionName><Stops>${[for (final (i, (stop, name)) in stops.indexed) '<StopPointInPattern><StopPointRef>$stop</StopPointRef><StopName>$name</StopName>'
          '<Location><Latitude>42.0${i}1234567</Latitude><Longitude>-4.5</Longitude></Location><Order>${i + 1}</Order>'
          '${i == stops.length - 1 ? '' : '<OnwardLinkShape><Point><Latitude>42.0$i</Latitude>'
                    '<Longitude>-4.5</Longitude></Point><Point><Latitude>42.0${i}5</Latitude>'
                    '<Longitude>-4.51</Longitude></Point></OnwardLinkShape>'}</StopPointInPattern>'].join()}</Stops></Direction>';

String line(String ref, String name, List<String> directions) =>
    '<AnnotatedLineRef xmlns="http://www.siri.org.uk/siri"><LineRef>$ref</LineRef><LineName>$name</LineName>'
    '<Directions>${directions.join()}</Directions></AnnotatedLineRef>';

String frame(String line, String direction, String to, List<List<(String, String)>> trips) =>
    '<DatedTimetableVersionFrame><LineRef>$line</LineRef><DirectionRef>$direction</DirectionRef>'
    '<DestinationDisplay>$to</DestinationDisplay>${[
      for (final calls in trips) '<DatedVehicleJourney><DatedCalls>${[for (final (stop, time) in calls) '<DatedCall><StopPointRef>$stop</StopPointRef><AimedArrivalTime>$time</AimedArrivalTime></DatedCall>'].join()}</DatedCalls></DatedVehicleJourney>',
    ].join()}</DatedTimetableVersionFrame>';

void main() {
  const a = ('54', 'Avda. Manuel Rivera (Angelinas)'), b = ('156', 'Ferial &amp; Andalucía'), c = ('35', 'Hospital');
  final lines = [
    line('1', 'SAN ANTONIO - CAMPUS', [
      direction('1', [a, b, c]),
      direction('2', [c, a]),
      direction('11', [a, c]),
    ]),
    line('7', 'PLAZA DE LEÓN - CEMENTERIO', [
      direction('1', [a, b]),
    ]),
  ].join();
  List<(String, String)> full(String day, String hour) => [
    ('54', '${day}T$hour:00:00+01:00'),
    ('156', '${day}T$hour:10:00+01:00'),
    ('35', '${day}T$hour:20:00+01:00'),
  ];
  final timetables = [
    frame('1', '1', 'Hospital', [full('2027-01-04', '08'), full('2027-01-04', '09'), full('2027-01-06', '08')]) +
        frame('1', '11', 'Hospital', [
          [('54', '2027-01-04T23:50:00+01:00'), ('35', '2027-01-05T00:05:00+01:00')],
        ]),
    frame('1', '2', 'Angelinas', [
          [('35', '2027-01-04T10:00:00+01:00'), ('54', '2027-01-04T10:15:00+01:00')],
        ]) +
        frame('7', '1', 'Cementerio', []),
  ];
  final (:data, :shapes) = buildSiri('palencia', lines, timetables, from: '2027-01-03');
  final catalog = GtfsCatalog(data);

  List<String> starts(String route, String day) => [
    for (final t in catalog.schedule.tripsOn(route, day).trips) t.departure.toIso8601String().substring(11, 16),
  ];

  test('lines keep the id and the name they had in the feed of ALSA; those without trips are left out', () {
    expect(
      [for (final l in data['lines']) (l['id'], l['code'], l['name'], l['color'])],
      [('palencia:1', '1', 'San Antonio - Campus', 'DE5433')],
    );
    expect([for (final r in data['routes']) r['id']], ['palencia:1-0', 'palencia:1-1']);
  });

  test('each day has its own trips, and the variants of a direction go together', () {
    expect(starts('palencia:1-0', '2027-01-04'), ['07:00', '08:00', '22:50']);
    expect(starts('palencia:1-1', '2027-01-04'), ['09:00']);
    expect(starts('palencia:1-0', '2027-01-06'), ['07:00']);
  });

  test('a trip over midnight belongs to the day it starts', () {
    final night = catalog.schedule.tripsOn('palencia:1-0', '2027-01-04').trips.last;
    expect(night.arrival, DateTime.utc(2027, 1, 4, 23, 5));
    expect(starts('palencia:1-0', '2027-01-05'), isEmpty);
  });

  test('a day without trips is told from one without a timetable yet', () {
    bool published(String day) => catalog.schedule.tripsOn('palencia:1-0', day).published;
    expect([for (var d = 2; d <= 7; d++) published('2027-01-0$d')], [false, true, true, true, true, false]);
  });

  test('a route shows the stops and the shape of its commonest trip', () {
    expect(data['route_stops']['palencia:1-0'], [
      for (final s in ['54', '156', '35']) 'palencia:${alsaStopId(s)}',
    ]);
    expect(catalog.routeById['palencia:1-0']!['shape'], '1-1');
    expect(shapes['1-1'], [
      [-4.5, 42.0],
      [-4.51, 42.005],
      [-4.5, 42.01],
      [-4.51, 42.015],
    ]);
  });

  test("stops have PALBUS' number and name, and ALSA's id", () {
    final stop = catalog.stopById['palencia:0006215800000001']!;
    expect((stop['code'], stop['name'], stop['lat']), ('156', 'Ferial & Andalucía', 42.011235));
    expect(alsaStopId('54'), '0006205400000001');
    for (final ref in ['4', '54', '129', '156', '157', '158', '159', '160', '161', '162', '163']) {
      expect(palbusRef(alsaStopId(ref)), ref);
    }
    expect(palbusRef('0006202300000001'), null, reason: 'PALBUS does not have it');
    expect(palbusRef('a'), null);
  });

  test("Avanza's cities: full names, last stop as destination and night trips of the day before", () {
    String stop(String ref, String names) =>
        '<StopPointInPattern><StopPointRef>$ref</StopPointRef>$names<Location><Latitude>40.6</Latitude>'
        '<Longitude>-4.6</Longitude></Location></StopPointInPattern>';
    final lines = line('4', 'X', [
      '<Direction><DirectionRef>11</DirectionRef><Stops>'
          '${stop('54', '<StopName xml:lang="">San Franci</StopName><StopName xml:lang="es-ES">San Francisco</StopName>')}'
          '${stop('171', '<StopName xml:lang="">PINAR</StopName>')}</Stops></Direction>',
    ]);
    final timetable = frame('4', '11', 'San Franci', [
      [('54', '2027-01-04T10:00:00+01:00'), ('171', '2027-01-04T10:15:00+01:00')],
      [('54', '2027-01-05T00:30:00+01:00'), ('171', '2027-01-05T00:45:00+01:00')],
      // Segovia has calls without a stop.
    ]).replaceFirst('<DatedCalls>', '<DatedCalls><DatedCall><VisitNumber>3</VisitNumber></DatedCall>');
    final (:data, shapes: _) = buildSiri(
      'avila',
      lines,
      [timetable],
      from: '2027-01-04',
      stopNames: {'171': 'El Pinar'},
    );
    final catalog = GtfsCatalog(data);
    expect(
      [for (final s in data['stops']) (s['id'], s['name'], s['province_id'])],
      [('avila:54', 'San Francisco', '5'), ('avila:171', 'El Pinar', '5')],
    );
    expect(catalog.routeById['avila:4-0']!['headsign'], 'El Pinar');
    expect((data['lines'] as List).single['name'], 'Escuela de Policía - El Pinar');
    final day = catalog.schedule.tripsOn('avila:4-0', '2027-01-04').trips;
    expect([for (final t in day) t.departure], [DateTime.utc(2027, 1, 4, 9), DateTime.utc(2027, 1, 4, 23, 30)]);
    expect(catalog.schedule.tripsOn('avila:4-0', '2027-01-05').published, isFalse);
  });

  test('an answer without trips, or with unknown stops, is refused', () {
    expect(
      () => buildSiri('palencia', lines, [
        timetables.first.replaceAll('<StopPointRef>35<', '<StopPointRef>99<'),
      ], from: '2027-01-03'),
      throwsFormatException,
    );
    expect(() => buildSiri('palencia', lines, [frame('7', '1', 'x', [])], from: '2027-01-03'), throwsFormatException);
  });
}
