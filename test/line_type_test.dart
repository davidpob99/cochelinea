import 'package:cochelinea/catalog.dart';
import 'package:cochelinea/i18n.dart';
import 'package:cochelinea/line_type.dart';
import 'package:cochelinea/lines_screen.dart';
import 'package:cochelinea/models.dart';
import 'package:cochelinea/operator_sheet.dart';
import 'package:cochelinea/sources/buscyl_source.dart';
import 'package:cochelinea/sources/source.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Line _line(String id, String code, {String? type, String? operator, String name = ''}) =>
    Line({'id': id, 'code': code, 'name': name, 'type': type, 'operator_id': operator});

String _title(Line l) => lineGroup(l).title;

/// Two of Buscyl's lines in Valladolid, one of them in a group that starts closed.
class _FakeBuscyl implements TransitSource {
  @override
  String get id => 'buscyl';
  @override
  String get name => 'Buscyl';
  @override
  Color get color => Colors.red;

  @override
  Future<Catalog> catalog() async => Catalog({
    'operators': [
      {'id': 'V1', 'company': 'ACME'},
    ],
    'lines': [
      {'id': 'm', 'code': 'M5', 'name': 'Cabezón', 'type': 'Metropolitana', 'operator_id': 'V1'},
      {'id': 'd', 'code': '9', 'name': 'Benafarces', 'type': 'Demanda', 'operator_id': 'V1'},
    ],
    'routes': [
      {'id': 'm0', 'line_id': 'm', 'is_main': true},
      {'id': 'd0', 'line_id': 'd', 'is_main': true},
    ],
    'stops': [
      {'id': 's', 'name': 'Plaza', 'lat': 41.6, 'lon': -4.7, 'province_id': '47'},
    ],
    'route_stops': {
      'm0': ['s'],
      'd0': ['s'],
    },
  });

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final original = Sources.all;
  setUp(() => lang.value = 'es');
  tearDown(() => Sources.all = original);

  test('Buscyl lines use the type of the API, not the brackets of their name', () {
    expect(
      _title(_line('x', '1', type: 'Regular sin reserva', name: 'A-B (Prestación Conjunta)')),
      'Regulares sin reserva',
    );
    expect(_title(_line('x', '1', type: 'Prestación conjunta')), 'Prestación conjunta');
    expect(_title(_line('x', '1', type: 'New type')), 'Otras');
    expect(_title(_line('x', '1')), 'Otras');
  });

  test('city lines are told apart by their code', () {
    for (final (source, code, title) in [
      ('auvasa', '1', 'AUVASA · Urbanas'),
      ('auvasa', 'C1', 'AUVASA · Urbanas'),
      ('auvasa', 'H', 'AUVASA · Urbanas'),
      ('auvasa', 'LP', 'AUVASA · Lanzaderas y universidad'),
      ('auvasa', 'U8', 'AUVASA · Lanzaderas y universidad'),
      ('auvasa', 'M1', 'AUVASA · Matinales'),
      ('auvasa', 'P13', 'AUVASA · Polígonos'),
      ('auvasa', 'PSC2', 'AUVASA · Polígonos'),
      ('auvasa', 'B5', 'AUVASA · Búho'),
      ('auvasa', 'F6', 'AUVASA · Fútbol'),
      ('burgos', '73', 'SMYT · Polígonos'),
      ('burgos', '88', 'SMYT · Búho'),
      ('burgos', 'C1', 'SMYT · Urbanas'),
      ('salamanca', '91', 'Salamanca de Transportes · Nocturnas'),
      ('leon', '534', 'ALESA · Universidad'),
      ('palencia', '1', 'PALBUS · Urbanas'),
      ('segovia', 'B', 'Avanza Segovia · Búho'),
    ]) {
      expect(_title(_line('$source:$code', code)), title, reason: '$source $code');
    }
    expect(lineGroup(_line('auvasa:1', '1')).label, 'AUVASA · Urbana');
  });

  test('trains are grouped by product', () {
    expect(_title(_line('renfe:x', 'R', operator: 'renfe:R')), 'Trenes · Regional');
    expect(_title(_line('renfe:x', 'X', operator: 'renfe:X')), 'Trenes · Otras');
  });

  test('city networks go first and trains last; lines keep their order', () {
    final groups = groupLines([
      _line('renfe:1', 'AV', operator: 'renfe:AV'),
      _line('a', '1', type: 'Demanda'),
      _line('b', '2', type: 'Metropolitana'),
      _line('auvasa:71', 'B1'),
      _line('auvasa:2', '2'),
      _line('auvasa:10', '10'),
    ]);
    expect(
      [for (final (g, _) in groups) g.title],
      ['AUVASA · Urbanas', 'AUVASA · Búho', 'Metropolitanas', 'A la demanda', 'Trenes · Avant'],
    );
    expect([for (final l in groups.first.$2) l.code], ['2', '10']);
  });

  test('operators keep their contact details; the booking page only if it is another one', () {
    Map<String, dynamic> json(String booking) => operatorJson({
      'iIdOperator': 'V053 ',
      'sName': 'VACL-053',
      'sOperator': 'LA REGIONAL  S A',
      'sPhone': null,
      'sUrl': 'https://a.es/',
      'sAdvanceBookingUrl': booking,
      'sBusinessGroup': '',
    });
    final o = Operator(json('https://a.es'));
    expect((o.id, o.name, o.phone, o.url, o.group), ('V053', 'LA REGIONAL S A', null, 'https://a.es/', null));
    expect(o.bookingUrl, isNull);
    expect(Operator(json('https://tickets.a.es')).bookingUrl, 'https://tickets.a.es');
  });

  testWidgets('groups open and close, and searching opens them', (tester) async {
    Sources.all = [_FakeBuscyl()];
    await tester.pumpWidget(const MaterialApp(home: LinesScreen()));
    await tester.pumpAndSettle();
    await tester.dragUntilVisible(find.text('VA'), find.text('BU'), const Offset(-100, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('VA'));
    await tester.pumpAndSettle();
    expect(find.text('Cabezón'), findsOneWidget);
    expect(find.text('Benafarces'), findsNothing);

    await tester.tap(find.text('A LA DEMANDA'));
    await tester.tap(find.text('METROPOLITANAS'));
    await tester.pumpAndSettle();
    expect(find.text('Cabezón'), findsNothing);
    expect(find.text('Benafarces'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'cabez');
    await tester.pumpAndSettle();
    expect(find.text('Cabezón'), findsOneWidget);
    expect(find.text('A LA DEMANDA'), findsNothing);
  });

  testWidgets('the operator sheet only shows the details there are', (tester) async {
    final operator = Operator({'id': 'V1', 'company': 'ACME', 'phone': '983308088', 'url': 'https://www.acme.es/x'});
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) =>
                TextButton(onPressed: () => showOperatorSheet(context, operator), child: const Text('go')),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('983 308 088'), findsOneWidget);
    expect(find.text('acme.es'), findsOneWidget);
    expect(find.text('Reservar'), findsNothing);
  });
}
