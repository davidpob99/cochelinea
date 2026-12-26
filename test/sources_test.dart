import 'package:cochelinea/api.dart';
import 'package:cochelinea/catalog.dart';
import 'package:cochelinea/favorites.dart';
import 'package:cochelinea/favorites_screen.dart';
import 'package:cochelinea/lines_screen.dart';
import 'package:cochelinea/sources/source.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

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

  test('fails when every source is down', () {
    Sources.all = [_Fake('a', down: true), _Fake('b', down: true)];
    expect(Api.lines(), throwsException);
  });
}
