import 'dart:convert';
import 'dart:io';

import 'package:cochelinea/map_filter.dart';
import 'package:cochelinea/models.dart';
import 'package:cochelinea/sources/biki_source.dart';
import 'package:cochelinea/station_icon.dart';
import 'package:cochelinea/station_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

BikeStation station(int mechanical, int electric, int docks, {bool renting = true}) => BikeStation(
  id: 'biki:1',
  name: 'Plaza',
  lat: 0,
  lon: 0,
  mechanical: mechanical,
  electric: electric,
  docks: docks,
  renting: renting,
);

void main() {
  // Real answer of 24 Dec 2026, cut down to three stations.
  Map<String, dynamic> feeds() => jsonDecode(File('test/fixtures/biki.json').readAsStringSync());

  List<BikeStation> parse(Map f) =>
      parseStations(f['station_information'], f['vehicle_types'], f['station_status'], prefix: 'biki');

  test('joins the feeds, with bikes by kind and the number out of the name', () {
    final stations = parse(feeds());
    expect(stations, hasLength(3));
    final s = stations.first;
    expect((s.id, s.name, s.code), ('biki:2', 'Fuente Dorada', '1'));
    expect((s.mechanical, s.electric, s.docks), (10, 9, 8));
    expect((s.lat, s.lon), (41.65229, -4.72663));
    expect(s.renting && s.returning, isTrue);
  });

  test('a station out of service neither rents nor takes bikes', () {
    final f = feeds();
    f['station_status']['data']['stations'][0]['is_installed'] = false;
    final s = parse(f).first;
    expect((s.renting, s.returning), (false, false));
  });

  test('a station without status is left out, not shown as empty', () {
    final f = feeds();
    (f['station_status']['data']['stations'] as List).removeAt(0);
    expect(parse(f).map((s) => s.id), isNot(contains('biki:2')));
  });

  test('one request of each feed serves every screen', () async {
    final f = feeds(), asked = <String>[];
    final source = BikiSource(
      fetch: (feed) async {
        asked.add(feed);
        return f[feed];
      },
    );
    await source.stations();
    expect(await source.placesInBox(-4.727, 41.652, -4.726, 41.653), hasLength(1));
    expect((await source.searchStations('estacion')).single.name, 'Estación de Tren');
    expect((await source.searchStations('2')).single.name, 'Plaza Madrid');
    expect(asked, unorderedEquals(['station_information', 'vehicle_types', 'station_status']));
  });

  test('fails when the status is down', () {
    final f = feeds();
    final source = BikiSource(fetch: (feed) async => feed == 'station_status' ? throw Exception('down') : f[feed]);
    expect(source.stations(), throwsException);
  });

  test('the ring is shared between mechanical bikes, electric bikes and free docks', () {
    expect(ringSteps(station(0, 0, 20)), (0, 0), reason: 'empty');
    expect(ringSteps(station(10, 5, 15)), (8, 4));
    expect(ringSteps(station(20, 10, 0)), (16, 8), reason: 'full');
    expect(ringSteps(station(0, 7, 0)), (0, 24));
    expect(ringSteps(station(1, 1, 98)), (1, 1), reason: 'one bike shows');
    expect(ringSteps(station(99, 0, 1)), (23, 0), reason: 'one free dock shows');
    expect(ringSteps(station(50, 1, 0)), (23, 1));
  });

  testWidgets('the map filter offers trains and bikes only where there are some', (tester) async {
    final changes = <(String, bool)>[];
    Widget filter({required bool hasBikes, bool hasTrains = false}) => MaterialApp(
      home: Material(
        child: MapFilter(
          buses: true,
          trains: true,
          bikes: false,
          hasTrains: hasTrains,
          hasBikes: hasBikes,
          onBuses: (on) => changes.add(('buses', on)),
          onTrains: (on) => changes.add(('trains', on)),
          onBikes: (on) => changes.add(('bikes', on)),
        ),
      ),
    );
    await tester.pumpWidget(filter(hasBikes: false));
    expect(find.byType(IconButton), findsOneWidget);
    await tester.pumpWidget(filter(hasBikes: true));
    await tester.tap(find.byType(IconButton).first);
    await tester.tap(find.byType(IconButton).last);
    expect(changes, [('buses', false), ('bikes', true)]);
    await tester.pumpWidget(filter(hasBikes: false, hasTrains: true));
    await tester.tap(find.byIcon(Icons.train));
    expect(changes.last, ('trains', false));
  });

  testWidgets('the ring is painted as a PNG', (tester) async {
    final png = await tester.runAsync(() => stationIcon((8, 4), 2));
    expect(png!.take(4), [0x89, 0x50, 0x4E, 0x47]);
  });

  testWidgets('the status shows the counts and warns when bikes cannot be taken', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: Material(child: StationStatus(Future.value(station(3, 4, 12, renting: false))))),
    );
    await tester.pump();
    for (final n in ['3', '4', '12']) {
      expect(find.text(n), findsOneWidget);
    }
    expect(find.textContaining(RegExp('taken|coger')), findsOneWidget);
    expect(find.textContaining(RegExp('returned|dejar')), findsNothing);
  });
}
