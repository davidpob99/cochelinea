import 'package:cochelinea/i18n.dart';
import 'package:cochelinea/models.dart';
import 'package:cochelinea/planner/itinerary_screen.dart';
import 'package:cochelinea/planner/place_picker.dart';
import 'package:cochelinea/planner/planner.dart';
import 'package:cochelinea/planner/planner_screen.dart';
import 'package:cochelinea/planner/timetables.dart';
import 'package:cochelinea/sources/source.dart';
import 'package:cochelinea/catalog.dart';
import 'package:cochelinea/sources/gtfs_schedule.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'gtfs_sample.dart';

class _City implements TransitSource {
  final GtfsCatalog? _catalog;
  _City(this._catalog, {this.id = 'city'});

  @override
  final String id;
  @override
  String get name => id.toUpperCase();
  @override
  Color get color => Colors.green;
  @override
  Future<Catalog> catalog() async => _catalog ?? (throw Exception('down'));
  @override
  Future<GtfsSchedule> timetable() async => (_catalog ?? (throw Exception('down'))).schedule;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final original = Sources.all;
  setUp(() {
    lang.value = 'es';
    Sources.all = [_City(GtfsCatalog(sampleGtfs().data)), _City(null, id: 'other')];
  });
  tearDown(() => Sources.all = original);

  const a = (lat: 41.60, lon: -4.70), c = (lat: 41.62, lon: -4.72);
  // The sample is in Madrid time; the search takes the day of the device.
  final morning = DateTime.utc(2027, 1, 11, 6, 30);

  test('searches in the sources that work and tells which do not', () async {
    final found = await planJourney(a, c, morning);
    expect(found.missing, ['OTHER']);
    final rides = found.itineraries.expand((i) => i.rides).toList();
    expect(rides.first.start, DateTime.utc(2027, 1, 11, 7));
    expect(found.lines[rides.first.routeId]!.code, '2');
    expect(found.stops['city:c']!.name, 'South');
  });

  test('a day without timetable is not a day without routes', () {
    expect(planJourney(a, c, DateTime.utc(2028, 1, 11, 12)), throwsA(isA<NoTimetable>()));
  });

  test('long walks are in kilometres', () {
    expect(
      [
        for (final m in [999, 1000, 1436]) formatDistance(m),
      ],
      ['999 m', '1,0 km', '1,4 km'],
    );
    lang.value = 'en';
    expect(formatDistance(1436), '1.4 km');
  });

  test('part of a shape between two stops', () {
    final shape = [
      for (var i = 0; i <= 10; i++) [-4.0, 41 + i / 100],
    ];
    expect(clipShape(shape, (lat: 41.02, lon: -4), (lat: 41.05, lon: -4)), shape.sublist(2, 6));
    expect(clipShape(shape, (lat: 41.05, lon: -4), (lat: 41.02, lon: -4)), isNull);
    expect(clipShape(shape, (lat: 42, lon: -4), (lat: 41.02, lon: -4)), isNull);
  });

  Widget screen(Future<Journeys> Function(Point, Point, DateTime) plan) => MaterialApp(
    home: PlannerScreen(from: const PlannerPlace('Casa', a), to: const PlannerPlace('Trabajo', c), plan: plan),
  );

  testWidgets('shows the routes and swaps both ends', (tester) async {
    final asked = <(Point, Point)>[];
    // Outside the fake clock of the test: it uses an isolate.
    final journeys = (await tester.runAsync(() => planJourney(a, c, morning)))!;
    await tester.pumpWidget(
      screen((from, to, _) async {
        asked.add((from, to));
        return journeys;
      }),
    );
    await tester.pumpAndSettle();
    expect(find.text('Cómo llegar'), findsOneWidget);
    final first = journeys.itineraries.firstWhere((i) => i.rides.isNotEmpty);
    expect(find.text('${hhmm(first.start)} → ${hhmm(first.end)}'), findsWidgets);
    expect(find.text('Directo'), findsWidgets);
    expect(find.text('Sin horario para ese día: OTHER'), findsOneWidget);
    await tester.tap(find.byTooltip('Intercambiar'));
    await tester.pumpAndSettle();
    expect(asked, [(a, c), (c, a)]);
  });

  testWidgets('explains why there are no routes', (tester) async {
    await tester.pumpWidget(screen((_, _, _) async => throw const NoTimetable()));
    await tester.pumpAndSettle();
    expect(find.text('Horario aún no publicado'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(screen((_, _, _) async => const Journeys([], stopsNearTo: false)));
    await tester.pumpAndSettle();
    expect(find.text('No hay paradas cerca del destino.'), findsOneWidget);
  });
}
