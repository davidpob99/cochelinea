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
