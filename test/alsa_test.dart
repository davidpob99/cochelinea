import 'package:flutter_test/flutter_test.dart';

import '../tool/alsa.dart';
import '../tool/build_gtfs.dart';

/// A feed with one outward and one return trip of each route of [city], and an intercity route.
/// [tripsOf] replaces the destinations of some routes: route id → (headsign, direction_id).
Map<String, List<Row>> feed(
  String city, {
  Map<String, List<(String, String)>> tripsOf = const {},
  Set<String> without = const {},
}) {
  final routes = [
    for (final l in alsaCities[city]!.lines)
      for (final r in l.routes)
        if (!without.contains(r)) r,
    '1',
  ];
  final trips = [
    for (final r in routes)
      for (final (i, (headsign, direction)) in (tripsOf[r] ?? [('There', '0'), ('Back', '1')]).indexed)
        {'route_id': r, 'service_id': 'S$r', 'trip_id': '$r-$i', 'trip_headsign': headsign, 'direction_id': direction},
  ];
  return {
    'agency': parseTable('agency_id,agency_name,agency_timezone\n300,ALSA,Europe/Madrid\n'),
    'routes': [
      for (final r in routes)
        {'route_id': r, 'agency_id': '300', 'route_short_name': 'ALSA - $r', 'route_long_name': 'Route $r'},
    ],
    'trips': trips,
    'stop_times': [
      for (final t in trips)
        for (final (i, stop) in ['a', 'b'].indexed)
          {'trip_id': t['trip_id']!, 'departure_time': '08:0$i:00', 'stop_id': stop, 'stop_sequence': '$i'},
    ],
    'stops': parseTable('stop_id,stop_name,stop_lat,stop_lon\na,Av. Asturias -P,42.0,-4.5\nb,El Valle,42.1,-4.5\n'),
    'calendar_dates': [
      for (final r in routes) {'service_id': 'S$r', 'date': '20270111', 'exception_type': '1'},
    ],
  };
}

Map<String, dynamic> build(String city, Map<String, List<Row>> gtfs) =>
    buildGtfs(selectAlsa(gtfs, city), prefix: city, provinceOf: (_) => '1', mergeDays: true).data;

List<(String, String)> routesOf(Map<String, dynamic> data, String line) => [
  for (final r in data['routes'])
    if (r['line_id'] == line) (r['id'] as String, r['headsign'] as String),
];

void main() {
  test('only the city lines are kept, with clean codes, names and operator', () {
    final data = build('leon', feed('leon'));
    expect(
      [for (final l in data['lines']) l['code']],
      ['1', '2', '3', '4', '5', '6', '7c', '8', '9c', '10', '11', '12', '13', '534'],
    );
    expect(data['lines'][0]['id'], 'leon:1');
    expect(data['lines'][0]['name'], 'Armunia - Hospitales');
    expect(data['operators'].single['name'], 'ALESA');
  });

  test("Palencia's outward and return routes are one line", () {
    final data = build(
      'palencia',
      feed(
        'palencia',
        tripsOf: {
          '12661': [('Campus-P', '0')],
          '12681': [('Av. Asturias -P', '1')],
        },
      ),
    );
    expect([for (final l in data['lines']) l['code']], ['1', '2', '3', '4', '5']);
    expect([for (final l in data['lines']) l['color']], ['DE5433', '00632E', '0C3183', 'F8B334', '97BF0D']);
    expect(routesOf(data, 'palencia:1'), [('palencia:1-0', 'Campus'), ('palencia:1-1', 'Av. Asturias')]);
    expect([for (final s in data['stops']) s['name']], ['Av. Asturias', 'El Valle']);
  });

  test("Palencia's stops have the number their live times are asked for by", () {
    final gtfs = feed('palencia');
    for (final table in ['stops', 'stop_times']) {
      for (final row in gtfs[table]!) {
        row['stop_id'] = row['stop_id'] == 'a' ? '0006206900000001' : '0006215800000001';
      }
    }
    expect({for (final s in build('palencia', gtfs)['stops']) s['code']}, {'69', '156'});
  });

  test('directions the feed mixes are told apart by destination', () {
    final data = build(
      'leon',
      feed(
        'leon',
        tripsOf: {
          '9652': [('Santo Domingo. Alfonso V', '0'), ('Demetrio Monteserín', '0')],
          '9659': [('Urbano Est.Autobuses', '0'), ('Urbano Est.Autobuses', '1')],
        },
      ),
    );
    expect(routesOf(data, 'leon:2'), [('leon:2-0', 'Santo Domingo. Alfonso V'), ('leon:2-1', 'Demetrio Monteserín')]);
    expect(routesOf(data, 'leon:9c'), hasLength(1), reason: 'circular');
    expect(routesOf(data, 'leon:1'), hasLength(2), reason: "the feed's directions are right");
  });

  test('in a tie, a direction shows its longest trip', () {
    final gtfs = feed(
      'palencia',
      tripsOf: {
        '12661': [('Campus', '0'), ('Campus', '0')],
      },
    );
    gtfs['stops']!.add({'stop_id': 'c', 'stop_name': 'Campus', 'stop_lat': '42.2', 'stop_lon': '-4.5'});
    gtfs['stop_times']!.add({'trip_id': '12661-1', 'departure_time': '08:02:00', 'stop_id': 'c', 'stop_sequence': '2'});
    expect(build('palencia', gtfs)['route_stops']['palencia:1-0'], ['palencia:a', 'palencia:b', 'palencia:c']);
  });

  test('a missing line is refused, unless it is optional', () {
    expect(() => selectAlsa(feed('leon', without: {'9653'}), 'leon'), throwsFormatException);
    expect(() => selectAlsa(feed('palencia', without: {'12685'}), 'palencia'), throwsFormatException);
    expect(build('leon', feed('leon', without: {'5068'}))['lines'], hasLength(13));
  });
}
