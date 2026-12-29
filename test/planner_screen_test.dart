import 'package:cochelinea/i18n.dart';
import 'package:cochelinea/models.dart';
import 'package:cochelinea/planner/addresses.dart';
import 'package:cochelinea/planner/itinerary_screen.dart';
import 'package:cochelinea/planner/place_picker.dart';
import 'package:cochelinea/planner/planner.dart';
import 'package:cochelinea/planner/planner_screen.dart';
import 'package:cochelinea/planner/saved_places.dart';
import 'package:cochelinea/planner/timetables.dart';
import 'package:cochelinea/sources/source.dart';
import 'package:cochelinea/catalog.dart';
import 'package:cochelinea/sources/gtfs_schedule.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  final original = Sources.all, originalFetch = Addresses.fetch;
  setUp(() {
    lang.value = 'es';
    Sources.all = [_City(GtfsCatalog(sampleGtfs().data)), _City(null, id: 'other')];
    Addresses.fetch = (_) async => [];
  });
  tearDown(() {
    Sources.all = original;
    Addresses.fetch = originalFetch;
  });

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

  Widget screen(Future<Journeys> Function(Point, Point, DateTime, {bool bikes}) plan) => MaterialApp(
    home: PlannerScreen(from: const PlannerPlace('Casa', a), to: const PlannerPlace('Trabajo', c), plan: plan),
  );

  testWidgets('shows the routes and swaps both ends', (tester) async {
    final asked = <(Point, Point)>[];
    // Outside the fake clock of the test: it uses an isolate.
    final journeys = (await tester.runAsync(() => planJourney(a, c, morning)))!;
    await tester.pumpWidget(
      screen((from, to, _, {bikes = true}) async {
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
    await tester.pumpWidget(screen((_, _, _, {bikes = true}) async => throw const NoTimetable()));
    await tester.pumpAndSettle();
    expect(find.text('Horario aún no publicado'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(screen((_, _, _, {bikes = true}) async => const Journeys([], stopsNearTo: false)));
    await tester.pumpAndSettle();
    expect(find.text('No hay paradas cerca del destino.'), findsOneWidget);
  });

  group('addresses', () {
    const street = {'id': '1', 'type': 'callejero', 'address': 'CALLE SOUTH, Burgos', 'province': 'Burgos'};

    /// Opens the picker of the destination and types.
    Future<List<Point>> search(WidgetTester tester, String text) async {
      final asked = <Point>[];
      await tester.pumpWidget(
        MaterialApp(
          home: PlannerScreen(
            from: const PlannerPlace('Aquí', a),
            plan: (_, to, _, {bikes = true}) async {
              asked.add(to);
              return const Journeys([]);
            },
          ),
        ),
      );
      await tester.tap(find.text('Destino'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), text);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      return asked;
    }

    testWidgets('a street is placed when chosen, and stops are not offered', (tester) async {
      Addresses.fetch = (url) async => url.path.endsWith('find')
          ? {...street, 'lat': 41.5, 'lng': -4.5}
          : [
              {...street, 'lat': 0.0, 'lng': 0.0},
            ];
      final asked = await search(tester, 'south');
      expect(find.text('South'), findsNothing);
      await tester.tap(find.text('Calle South'));
      await tester.pumpAndSettle();
      expect(asked, [(lat: 41.5, lon: -4.5)]);
      expect(find.text('Calle South, Burgos'), findsOneWidget);
    });

    testWidgets('one that cannot be placed is told', (tester) async {
      Addresses.fetch = (url) async => url.path.endsWith('find') ? throw Exception('down') : [street];
      expect(await search(tester, 'south'), isEmpty);
      await tester.tap(find.text('Calle South'));
      await tester.pump();
      await tester.pump();
      expect(find.text('No se ha podido situar. Elígelo en el mapa.'), findsOneWidget);
    });

    testWidgets('a failure of the server is told', (tester) async {
      Addresses.fetch = (_) async => throw Exception('down');
      await search(tester, 'south');
      expect(find.text('No se pudieron cargar las direcciones'), findsOneWidget);
    });

    testWidgets('no results', (tester) async {
      await search(tester, 'zzzz');
      expect(find.text('Sin resultados.'), findsOneWidget);
    });
  });

  group('what the planner remembers', () {
    final prefs = PlannerPrefs.instance;
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await prefs.load();
    });

    test('places and bikes come back, home and work first and only once', () async {
      prefs.save(const SavedPlace(PlaceKind.other, c, 'Gimnasio'));
      prefs.save(const SavedPlace(PlaceKind.work, a));
      prefs.save(const SavedPlace(PlaceKind.home, a));
      prefs.save(const SavedPlace(PlaceKind.home, c));
      prefs.bikes = false;
      await pumpEventQueue();
      final again = PlannerPrefs();
      await again.load();
      expect([for (final p in again.places) (p.name, p.point)], [('Casa', c), ('Trabajo', a), ('Gimnasio', c)]);
      expect(again.bikes, false);
      prefs.remove(prefs.places.first);
      expect(prefs.of(PlaceKind.home), isNull);
    });

    testWidgets('without bikes, the search is told so and done again', (tester) async {
      final asked = <bool>[];
      await tester.pumpWidget(
        screen((_, _, _, {bikes = true}) async {
          asked.add(bikes);
          return const Journeys([]);
        }),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bici'));
      await tester.pumpAndSettle();
      expect(asked, [true, false]);
      expect(prefs.bikes, false);
    });

    testWidgets('a saved place is one tap away, and can be chosen and removed in the list', (tester) async {
      prefs.save(const SavedPlace(PlaceKind.home, c));
      final asked = <Point>[];
      await tester.pumpWidget(
        MaterialApp(
          home: PlannerScreen(
            from: const PlannerPlace('Aquí', a),
            plan: (_, to, _, {bikes = true}) async {
              asked.add(to);
              return const Journeys([]);
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ActionChip, 'Casa'));
      await tester.pumpAndSettle();
      expect(asked, [c]);
      await tester.tap(find.text('Origen'));
      await tester.pumpAndSettle();
      expect(find.text('Añadir trabajo'), findsOneWidget);
      expect(find.text('Añadir casa'), findsNothing);
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Eliminar'));
      await tester.pumpAndSettle();
      expect(find.text('Añadir casa'), findsOneWidget);
    });

    testWidgets('home is saved from an address and used at once', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: PlannerScreen(from: PlannerPlace('Aquí', a), plan: _none),
        ),
      );
      await tester.tap(find.text('Destino'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Añadir casa'));
      await tester.pumpAndSettle();
      expect(find.text('Sitios favoritos'.toUpperCase()), findsNothing);
      Addresses.fetch = (_) async => [
        {'id': '1', 'type': 'portal', 'address': 'CALLE SOUTH 1, Burgos', 'province': 'Burgos', 'lat': c.lat, 'lng': c.lon},
      ];
      await tester.enterText(find.byType(TextField), 'calle south');
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Calle South 1'));
      await tester.pumpAndSettle();
      expect(prefs.of(PlaceKind.home)!.point, c);
      expect(find.text('Casa'), findsOneWidget);
    });
  });
}

Future<Journeys> _none(Point from, Point to, DateTime when, {bool bikes = true}) async => const Journeys([]);
