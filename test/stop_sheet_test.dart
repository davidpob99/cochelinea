import 'package:cochelinea/api.dart';
import 'package:cochelinea/departures.dart';
import 'package:cochelinea/i18n.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final language = lang.value;
  setUp(() => lang.value = 'en');
  tearDown(() => lang.value = language);

  Future<void> show(WidgetTester tester, Future<List<LaterDeparture>> Function() later) async {
    final lines = {
      'city:1': Line({'id': 'city:1', 'code': '1', 'name': 'Centro'}),
    };
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: LaterDepartures(later()..ignore(), lines))));
    await tester.pumpAndSettle();
  }

  Departure at(DateTime time) => Departure(lineId: 'city:1', lineCode: '1', headsign: 'North', time: time);

  testWidgets('lines without more service today show the day and time of the next one', (tester) async {
    await show(tester, () async => [
      (departure: at(DateTime(2027, 1, 12, 7, 30)), skipped: false),
      (departure: at(DateTime(2027, 1, 16, 9)), skipped: true),
    ]);
    expect(find.text('NO MORE DEPARTURES TODAY'), findsOneWidget);
    expect(find.text('Tue, Jan 12, 07:30'), findsOneWidget);
    expect(find.text('Next departure'), findsOneWidget);
    expect(find.text('Next published departure'), findsOneWidget);
  });

  testWidgets('lines with the same code and headsign have their own row', (tester) async {
    final now = DateTime.now();
    Departure train(String line, int hours) => Departure(
      lineId: line,
      lineCode: 'R',
      headsign: 'Gijón',
      time: now.add(Duration(hours: hours)),
    );
    final list = DepartureList([train('a', 2), train('b', 3), train('a', 4)], const {});
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: list)));
    expect(find.text('To Gijón'), findsNWidgets(2));
    expect(
      find.text('${hhmm(now.add(const Duration(hours: 2)))} | ${hhmm(now.add(const Duration(hours: 4)))}'),
      findsOneWidget,
    );
  });

  testWidgets('nothing is added if there are none or they cannot be loaded', (tester) async {
    await show(tester, () async => []);
    expect(find.byType(Text), findsNothing);
    await show(tester, () async => throw Exception('down'));
    expect(find.byType(Text), findsNothing);
  });
}
