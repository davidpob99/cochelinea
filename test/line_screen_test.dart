import 'package:cochelinea/api.dart';
import 'package:cochelinea/catalog.dart';
import 'package:cochelinea/departures.dart';
import 'package:cochelinea/line_screen.dart';
import 'package:cochelinea/sources/source.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// A line with [directions] directions, each one with its own stop.
class _Fake implements TransitSource {
  final int directions;
  _Fake(this.directions);

  @override
  String get id => 'city';
  @override
  String get name => 'City';

  @override
  Future<Catalog> catalog() async => Catalog({
    'operators': [],
    'lines': [
      {'id': 'city:1', 'code': '1', 'name': 'Centro'},
    ],
    'routes': [
      for (var i = 0; i < directions; i++)
        {'id': 'city:1-$i', 'line_id': 'city:1', 'is_main': i == 0, 'public_id': '$i', 'name': 'Direction $i'},
    ],
    'stops': [
      for (var i = 0; i < directions; i++) {'id': 'city:s$i', 'name': 'Stop $i', 'lat': 41.6, 'lon': -4.7},
    ],
    'route_stops': {
      for (var i = 0; i < directions; i++) 'city:1-$i': ['city:s$i'],
    },
  });

  @override
  Future<List<List<double>>?> routeShape(String routeId) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A line of Buscyl with two routes to the north and one to the south.
class _Variants extends _Fake {
  _Variants() : super(0);

  @override
  String get id => 'buscyl';

  @override
  Future<DayTrips> trips(String routeId, DateTime day) async => DayTrips([
    Trip(id: routeId, departure: DateTime(day.year, day.month, day.day, routeId == 'buscyl:short' ? 9 : 8)),
  ]);

  @override
  Future<Catalog> catalog() async => Catalog({
    'operators': [],
    'lines': [
      {'id': 'buscyl:1', 'code': '1', 'name': 'Centro'},
    ],
    'routes': [
      for (final (i, (id, headsign)) in [('Long', 'NORTH'), ('Back', 'SOUTH'), ('Short', 'NORTH')].indexed)
        {
          'id': 'buscyl:${id.toLowerCase()}',
          'line_id': 'buscyl:1',
          'is_main': i < 2,
          'public_id': '$i',
          'name': id,
          'headsign': headsign,
        },
    ],
    'stops': [
      for (var i = 0; i < 3; i++) {'id': 'buscyl:s$i', 'name': 'Stop $i', 'lat': 41.6 + i * 0.01, 'lon': -4.7},
    ],
    'route_stops': {
      'buscyl:long': ['buscyl:s0', 'buscyl:s1', 'buscyl:s2'],
      'buscyl:back': ['buscyl:s2', 'buscyl:s1', 'buscyl:s0'],
      'buscyl:short': ['buscyl:s0', 'buscyl:s1'],
    },
  });
}

void main() {
  final original = Sources.all;
  setUp(() => Sources.all = [_Fake(2)]);
  tearDown(() => Sources.all = original);

  final line = Line({'id': 'city:1', 'code': '1', 'name': 'Centro'});

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> show(WidgetTester tester, Widget screen) async {
    await tester.pumpWidget(MaterialApp(home: screen));
    await settle(tester);
  }

  void expectDirection(int selected, int other) {
    expect(find.text('Stop $selected', skipOffstage: false), findsOneWidget);
    expect(find.text('Stop $other', skipOffstage: false), findsNothing);
  }

  testWidgets('opens in the given direction', (tester) async {
    await show(tester, LineScreen(line, routeId: 'city:1-1'));
    expectDirection(1, 0);
  });

  testWidgets('opens in the first direction without one, or with one of another line', (tester) async {
    await show(tester, LineScreen(line));
    expectDirection(0, 1);
    await tester.pumpWidget(const SizedBox());
    await show(tester, LineScreen(line, routeId: 'city:2-1'));
    expectDirection(0, 1);
  });

  testWidgets('the given direction is in sight among many', (tester) async {
    Sources.all = [_Fake(20)];
    await show(tester, LineScreen(line, routeId: 'city:1-15'));
    expectDirection(15, 0);
    expect(find.text('Direction 15').hitTestable(), findsOneWidget);
    expect(find.text('Direction 0').hitTestable(), findsNothing);
  });

  testWidgets('the routes of a direction are chosen apart', (tester) async {
    Sources.all = [_Variants()];
    await show(tester, LineScreen(Line({'id': 'buscyl:1', 'code': '1'}), routeId: 'buscyl:short'));
    // The toggle only has the directions; the given route is the one shown.
    expect(find.text('NORTH'), findsOneWidget);
    expect(find.text('SOUTH'), findsOneWidget);
    expect(find.text('Short', skipOffstage: false), findsOneWidget);
    expect(find.text('Stop 2', skipOffstage: false), findsNothing);

    final picker = find.byType(DropdownButtonFormField<String>, skipOffstage: false);
    await tester.ensureVisible(picker);
    await settle(tester);
    await tester.tap(picker);
    await settle(tester);
    await tester.tap(find.text('Long').last);
    await settle(tester);
    expect(find.text('Stop 2', skipOffstage: false), findsOneWidget);

    Future<void> expectTimetable(List<String> departures) async {
      await tester.tap(find.byIcon(Icons.schedule));
      await settle(tester);
      for (final time in ['08:00', '09:00']) {
        expect(find.text(time), departures.contains(time) ? findsOneWidget : findsNothing);
      }
      Navigator.pop(tester.element(find.byType(DraggableScrollableSheet)));
      await settle(tester);
    }

    // The timetable is the one of the chosen route, or of all of them.
    await expectTimetable(['08:00']);
    await tester.tap(picker);
    await settle(tester);
    await tester.tap(find.text('All routes').last);
    await settle(tester);
    await expectTimetable(['08:00', '09:00']);

    // A direction with a single route has nothing to choose.
    await tester.ensureVisible(find.text('SOUTH', skipOffstage: false));
    await settle(tester);
    await tester.tap(find.text('SOUTH'));
    await settle(tester);
    expect(picker, findsNothing);
  });

  final departure = Departure(
    routeId: 'city:1-1',
    lineId: 'city:1',
    lineCode: '1',
    headsign: 'North',
    time: DateTime(2027, 1, 12, 7, 30),
  );
  Future<void> expectOpens(WidgetTester tester, Widget list) async {
    await show(tester, Scaffold(body: list));
    await tester.tap(find.textContaining('North'));
    await settle(tester);
    expectDirection(1, 0);
  }

  testWidgets('a departure opens its direction', (tester) async {
    await expectOpens(tester, DepartureList([departure], {line.id: line}));
  });

  testWidgets('a later departure opens its direction', (tester) async {
    final later = Future.value([(departure: departure, skipped: false)]);
    await expectOpens(tester, LaterDepartures(later, {line.id: line}));
  });
}
