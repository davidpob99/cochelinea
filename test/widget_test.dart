import 'package:cochelinea/api.dart';
import 'package:cochelinea/sources/buscyl_source.dart';
import 'package:cochelinea/update_check.dart';
import 'package:cochelinea/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('map blockers add no HTML element outside the web', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Stack(
          children: [
            MapModalBlocker(),
            MapOverlay(child: Text('control')),
          ],
        ),
      ),
    );
    showDialog<void>(context: tester.element(find.text('control')), builder: (_) => const Text('dialog'));
    await tester.pumpAndSettle();
    expect(find.text('dialog'), findsOneWidget);
    expect(find.text('control'), findsOneWidget);
    expect(find.byType(HtmlElementView), findsNothing);
  });

  test('parses departure and computes minutes', () {
    final t = DateTime.now().toUtc().add(const Duration(minutes: 8, seconds: 30));
    final d = Departure(lineCode: '10700', headsign: 'Zamora', time: t);
    expect(d.minutes, 8);
    expect(hexColor('323E28').toARGB32(), 0xFF323E28);
  });

  test('trips are sorted by departure and may lack an arrival', () {
    final trips = parseTrips([
      {'iIdExpedicion': 'b', 'dtHora': '2027-01-11T15:00:00Z', 'dtHoraLlegada': null},
      {'iIdExpedicion': 'a', 'dtHora': '2027-01-11T07:25:00Z', 'dtHoraLlegada': '2027-01-11T08:20:00Z'},
    ]);
    expect([for (final t in trips) t.id], ['a', 'b']);
    expect(trips.first.arrival, DateTime.utc(2027, 1, 11, 8, 20));
    expect(trips.last.arrival, null);
  });

  test('compares versions by number', () {
    expect(isNewer('v1.10.0', '1.9.0'), true);
    expect(isNewer('v1.2', '1.1.9'), true);
    expect(isNewer('v1.1.1', '1.1.1'), false);
    expect(isNewer('v1.1', '1.1.0'), false);
    expect(isNewer('v1.0.9', '1.1.0'), false);
    expect(isNewer('nightly', '1.0.0'), false);
  });

  test('an update needs a file for the platform', () {
    final release = {
      'tag_name': 'v1.2.0',
      'html_url': 'https://example.com',
      'assets': [
        {'name': 'cochelinea-1.2.0.ipa'},
      ],
    };
    expect(updateFrom(release, '1.1.1', '.ipa'), (tag: 'v1.2.0', url: 'https://example.com'));
    expect(updateFrom(release, '1.1.1', '.apk'), null);
    expect(updateFrom(release, '1.2.0', '.ipa'), null);
  });

  test('knows the stores that notify by themselves', () {
    expect(storeNotifies('com.android.vending'), true);
    expect(storeNotifies('dev.imranr.obtainium.fdroid'), true);
    expect(storeNotifies('com.google.android.packageinstaller'), false);
    expect(storeNotifies(null), false);
  });

  final base = DateTime.utc(2026, 12, 22, 18);
  Departure at(String route, int minutes, {bool live = false}) => Departure(
    routeId: route,
    time: base.add(Duration(minutes: minutes)),
    live: live,
  );
  List<(String?, int, bool)> summary(List<Departure> ds) => [
    for (final d in ds) (d.routeId, d.time.difference(base).inMinutes, d.live),
  ];

  test('a live departure replaces its scheduled trip of the same route', () {
    expect(summary(mergeDepartures([at('A', 12, live: true)], [at('A', 10), at('A', 60), at('B', 13)])), [
      ('A', 12, true),
      ('B', 13, false),
      ('A', 60, false),
    ]);
  });

  test('a late bus replaces its own past trip, not the next one', () {
    expect(summary(mergeDepartures([at('A', 10, live: true)], [at('A', 0), at('A', 20)])), [
      ('A', 10, true),
      ('A', 20, false),
    ]);
  });

  test('a slightly early bus replaces its trip; unrelated trips stay', () {
    expect(summary(mergeDepartures([at('A', 8, live: true)], [at('A', 10), at('A', 40)])), [
      ('A', 8, true),
      ('A', 40, false),
    ]);
  });
}
