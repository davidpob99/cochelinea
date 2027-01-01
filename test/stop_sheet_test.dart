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

  testWidgets('nothing is added if there are none or they cannot be loaded', (tester) async {
    await show(tester, () async => []);
    expect(find.byType(Text), findsNothing);
    await show(tester, () async => throw Exception('down'));
    expect(find.byType(Text), findsNothing);
  });
}
