import 'package:cochelinea/api.dart';
import 'package:cochelinea/catalog.dart';
import 'package:cochelinea/favorites.dart';
import 'package:cochelinea/favorites_screen.dart';
import 'package:cochelinea/lines_screen.dart';
import 'package:cochelinea/sources/source.dart';
import 'package:cochelinea/stop_sheet.dart';
import 'package:cochelinea/widgets.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Fake implements TransitSource {
  @override
  final String id;
  final bool down;
  _Fake(this.id, {this.down = false});

  @override
  String get name => id.toUpperCase();
  @override
  Color get color => Colors.green;

  @override
  Future<Catalog> catalog() async => down
      ? throw Exception('$id is down')
      : Catalog({
          'operators': [],
          'lines': [
            {'id': '$id:1', 'code': '1', 'name': 'Centro'},
          ],
          'routes': [
            {'id': '$id:1-0', 'line_id': '$id:1', 'is_main': true},
          ],
          'stops': [
            {'id': '$id:s', 'name': 'Plaza', 'lat': 41.6, 'lon': -4.7, 'province_id': '47'},
          ],
          'route_stops': {
            '$id:1-0': ['$id:s'],
          },
        });

  @override
  Future<List<Alert>> alerts() async => [
    Alert(title: 'Detour', lineIds: {'$id:1'}),
    Alert(title: 'Closed stop', stopIds: {'$id:s'}),
    const Alert(title: 'Strike'),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeBikes implements StationSource {
  final bool down;
  _FakeBikes({this.down = false});

  @override
  String get id => 'bikes';
  @override
  String get name => 'BIKES';
  @override
  Color get color => Colors.orange;

  @override
  Future<List<BikeStation>> stations() async => down
      ? throw Exception('bikes are down')
      : const [
          BikeStation(
            id: 'bikes:1',
            name: 'Plaza Mayor',
            lat: 41.6,
            lon: -4.7,
            mechanical: 13,
            electric: 14,
            docks: 15,
          ),
        ];

  @override
  Future<List<BikeStation>> searchStations(String q) => stations();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final original = Sources.all;
  tearDown(() => Sources.all = original);

  test('ids pick their source; ids without a known prefix belong to Buscyl', () {
    final city = _Fake('city');
    Sources.all = [Sources.buscyl, city];
    expect(Sources.of('city:811'), city);
    expect(Sources.of('52aaee3e-fc5d-42f3-9a13-f18b2b2f2f45'), Sources.buscyl);
    expect(Sources.of('gone:1'), Sources.buscyl);
  });

  test('a source that is down does not hide the others', () async {
    Sources.all = [_Fake('a', down: true), _Fake('b')];
    expect([for (final l in await Api.lines(q: 'centro')) l.id], ['b:1']);
  });

  test('alerts come with their lines, by province', () async {
    Sources.all = [_Fake('a', down: true), _Fake('b')];
    final alerts = await Api.alerts(provinceId: '47');
    expect({for (final a in alerts) a.alert.title}, {'Detour', 'Closed stop', 'Strike'});
    expect(alerts.last.lines.single.id, 'b:1');
    expect(await Api.alerts(provinceId: '5'), isEmpty);
  });

  testWidgets('favorite lines can be filtered by source', (tester) async {
    Sources.all = [_Fake('a'), _Fake('b')];
    final favorites = Favorites.instance.lines;
    addTearDown(favorites.clear);
    favorites.addAll([
      Line({'id': 'a:1', 'code': '1', 'name': 'Line of A'}),
      Line({'id': 'b:1', 'code': '1', 'name': 'Line of B'}),
    ]);
    await tester.pumpWidget(const MaterialApp(home: LinesScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Line of A'), findsOneWidget);
    expect(find.text('Line of B'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'B'));
    await tester.pumpAndSettle();
    expect(find.text('Line of A'), findsNothing);
    expect(find.text('Line of B'), findsOneWidget);
  });

  testWidgets('favorite stops show and can be filtered by source', (tester) async {
    Sources.all = [_Fake('a'), _Fake('b')];
    final favorites = Favorites.instance.stops;
    addTearDown(favorites.clear);
    favorites.addAll([FavoriteStop('a:1', 'Stop of A', '10'), FavoriteStop('b:1', 'Stop of B', null)]);
    await tester.pumpWidget(const MaterialApp(home: FavoritesScreen()));
    await tester.pump();
    expect(find.text('Stop of A'), findsOneWidget);
    expect(find.text('A'), findsNWidgets(2), reason: 'the chip and the label');
    await tester.tap(find.widgetWithText(ChoiceChip, 'B'));
    await tester.pump();
    expect(find.text('Stop of A'), findsNothing);
    expect(find.text('Stop of B'), findsOneWidget);
    await tester.pumpWidget(const SizedBox()); // Stops its refresh timer.
  });

  test('reordering some favorite stops keeps the others in place and is saved', () async {
    SharedPreferences.setMockInitialValues({});
    final favorites = Favorites.instance.stops;
    addTearDown(favorites.clear);
    final [a1, b1, a2, a3] = [
      for (final id in ['a:1', 'b:1', 'a:2', 'a:3']) FavoriteStop(id, id, null),
    ];
    favorites.addAll([a1, b1, a2, a3]);
    Favorites.instance.reorder([a3, a1, a2]);
    expect(favorites, [a3, b1, a1, a2]);
    await pumpEventQueue();
    final restored = Favorites();
    await restored.load();
    expect(restored.stops.map((s) => s.id), ['a:3', 'b:1', 'a:1', 'a:2']);
  });

  testWidgets('favorite stops are reordered by holding and dragging them', (tester) async {
    SharedPreferences.setMockInitialValues({});
    Sources.all = [_Fake('a')];
    final favorites = Favorites.instance.stops;
    addTearDown(favorites.clear);
    favorites.addAll([
      for (final n in ['1', '2', '3']) FavoriteStop('a:$n', 'Stop $n', null),
    ]);
    await tester.pumpWidget(const MaterialApp(home: FavoritesScreen()));
    await tester.pump();

    Future<void> drag(String from, String to, double extra) async {
      final start = tester.getCenter(find.text(from)), end = tester.getCenter(find.text(to));
      final gesture = await tester.startGesture(start);
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
      // In small steps, as a finger does.
      for (var i = 1; i <= 10; i++) {
        await gesture.moveTo(Offset.lerp(start, Offset(start.dx, end.dy + extra), i / 10)!);
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pump(const Duration(milliseconds: 500));
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
    }

    await drag('Stop 3', 'Stop 1', -20);
    expect(favorites.map((s) => s.name), ['Stop 3', 'Stop 1', 'Stop 2']);
    await drag('Stop 1', 'Stop 2', 40);
    expect(favorites.map((s) => s.name), ['Stop 3', 'Stop 2', 'Stop 1']);

    // The first one is open until another is tapped. Open cards have a divider.
    expect(find.byType(Divider), findsOneWidget);
    await tester.tap(find.text('Stop 2'));
    await tester.pump();
    await tester.tap(find.text('Stop 1'));
    await tester.pump();
    await tester.pump();
    expect(find.byType(Divider), findsNWidgets(2));
    await tester.pumpWidget(const SizedBox()); // Stops its refresh timer.
  });

  test('a bike station has its own source, which has no lines', () {
    final bikes = _FakeBikes();
    Sources.all = [Sources.buscyl, bikes];
    expect(Sources.owner('bikes:1'), bikes);
    expect(Sources.owner('811'), Sources.buscyl);
    expect(Sources.transit, [Sources.buscyl]);
  });

  test('the search joins stops and bike stations, also if the bikes are down', () async {
    Sources.all = [_Fake('a'), _FakeBikes()];
    expect((await Api.searchPlaces('plaza')).map((p) => p.id), ['a:s', 'bikes:1']);
    Sources.all = [_Fake('a'), _FakeBikes(down: true)];
    expect((await Api.searchPlaces('plaza')).map((p) => p.id), ['a:s']);
  });

  testWidgets('a favorite bike station shows its bikes instead of departures', (tester) async {
    Sources.all = [_Fake('a'), _FakeBikes()];
    final favorites = Favorites.instance.stops;
    addTearDown(favorites.clear);
    favorites.addAll([FavoriteStop('bikes:1', 'Plaza Mayor', '1'), FavoriteStop('a:1', 'Stop of A', '10')]);
    await tester.pumpWidget(const MaterialApp(home: FavoritesScreen()));
    await tester.pump();
    for (final n in ['13', '14', '15']) {
      expect(find.text(n), findsOneWidget);
    }
    await tester.tap(find.widgetWithText(ChoiceChip, 'BIKES'));
    await tester.pump();
    expect(find.text('Stop of A'), findsNothing);
    expect(find.text('Plaza Mayor'), findsOneWidget);
    await tester.pumpWidget(const SizedBox()); // Stops its refresh timer.
  });

  test('fails when every source is down', () {
    Sources.all = [_Fake('a', down: true), _Fake('b', down: true)];
    expect(Api.lines(), throwsException);
  });

  testWidgets('lines with the same badge share it, and are chosen by name', (tester) async {
    Line line(String id, String code, String name) => Line({'id': id, 'code': code, 'name': name, 'color': 'C2500A'});
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: LineBadges([line('x:1', 'R', 'Soria'), line('x:2', 'R', 'León'), line('x:3', 'C1', 'Cistierna')]),
        ),
      ),
    );
    expect(find.byType(LineBadge), findsNWidgets(2));
    expect(find.text('León'), findsNothing);
    await tester.tap(find.text('R'));
    await tester.pumpAndSettle();
    expect(find.text('León'), findsOneWidget);
    expect(find.text('Soria'), findsOneWidget);
    expect(find.text('Cistierna'), findsNothing);
  });
}
