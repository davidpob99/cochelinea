import 'package:cochelinea/api.dart';
import 'package:cochelinea/i18n.dart';
import 'package:cochelinea/schedule_sheet.dart';
import 'package:cochelinea/sources/buscyl_source.dart';
import 'package:cochelinea/sources/source.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Trip _tripOn(DateTime day) => Trip(id: isoDate(day), departure: DateTime(day.year, day.month, day.day, 7, 30));

/// Only runs on [day].
class _Fake implements TransitSource {
  final DateTime day;
  final Future<NextService?> Function() next;
  _Fake(this.day, this.next);

  @override
  String get id => 'city';

  @override
  Future<DayTrips> trips(String routeId, DateTime day) async => DayTrips([if (day == this.day) _tripOn(day)]);

  @override
  Future<NextService?> nextService(List<String> routeIds, DateTime after, DateTime last) => next();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('sheet', () {
    final original = Sources.all, language = lang.value;
    final day = nextDay(DateTime.now(), 5);
    setUp(() => lang.value = 'en');
    tearDown(() {
      Sources.all = original;
      lang.value = language;
    });

    Future<void> open(WidgetTester tester, Future<NextService?> Function() next) async {
      Sources.all = [_Fake(day, next)];
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Text('home'))));
      showScheduleSheet(
        tester.element(find.text('home')),
        Direction('North', [
          BusRoute({'id': 'city:1', 'name': 'Route'}),
        ]),
      );
      await tester.pumpAndSettle();
      expect(find.text('No service on this day'), findsOneWidget);
    }

    testWidgets('tapping the next departure shows its day', (tester) async {
      await open(tester, () async => NextService(found: (day, _tripOn(day)), until: day));
      expect(find.textContaining(', 07:30'), findsOneWidget);
      await tester.tap(find.text('Next departure'));
      await tester.pumpAndSettle();
      expect(find.text('No service on this day'), findsNothing);
      expect(find.text('07:30'), findsOneWidget);
      expect(find.text(const DefaultMaterialLocalizations().formatFullDate(day)), findsOneWidget);
    });

    testWidgets('says when there could be an earlier one', (tester) async {
      await open(tester, () async => NextService(found: (day, _tripOn(day)), until: day, skipped: true));
      expect(find.text('Next published departure'), findsOneWidget);
    });

    testWidgets('without departures, says until when', (tester) async {
      await open(tester, () async => NextService(until: day));
      expect(find.textContaining('No departures published until'), findsOneWidget);
    });

    testWidgets('a failure does not look like a lack of departures', (tester) async {
      await open(tester, () async => throw Exception('down'));
      expect(find.textContaining('departure'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });
  });

  group('Buscyl', () {
    final after = DateTime(2027, 1, 1), last = DateTime(2027, 1, 31);
    late List<int> asked;
    setUp(() => asked = []);
    Future<List<Trip>> Function(DateTime) service(Set<int> days, {int? failing}) => (day) async {
      asked.add(day.day);
      if (day.day == failing) throw Exception('down');
      return [if (days.contains(day.day)) _tripOn(day)];
    };

    test('stops at the first week with service', () async {
      final next = await searchService(service({12, 14}), after, last);
      expect(next!.found!.$1, DateTime(2027, 1, 12));
      expect(asked, [for (var d = 2; d <= 15; d++) d]);
    });

    test('takes the earliest trip, asking for fewer days at a time', () async {
      Trip at(DateTime day, int hour) => Trip(id: '$hour', departure: DateTime(day.year, day.month, day.day, hour));
      final next = await searchService(
        (day) async {
          asked.add(day.day);
          return [
            if (day.day == 4) ...[at(day, 9), at(day, 8)],
          ];
        },
        after,
        last,
        daysAtOnce: 2,
      );
      expect(next!.found!.$2.departure.hour, 8);
      expect(asked, [2, 3, 4, 5]);
    });

    test('without service, looks at every day until the last one', () async {
      final next = await searchService(service({}), after, last);
      expect((next!.found, next.until), (null, last));
      expect(asked, [for (var d = 2; d <= 31; d++) d]);
      expect(await searchService(service({}), last, last), null);
    });

    test('a failure only matters before the first day with service', () async {
      expect((await searchService(service({3}, failing: 5), after, last))!.found!.$1, DateTime(2027, 1, 3));
      await expectLater(searchService(service({5}, failing: 3), after, last), throwsException);
    });

    test('later days are not published, without asking for them', () async {
      expect((await BuscylSource().trips('x', nextDay(DateTime.now(), 31))).published, false);
    });
  });
}
