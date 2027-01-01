import 'package:cochelinea/api.dart';
import 'package:cochelinea/catalog.dart';
import 'package:cochelinea/directions.dart';
import 'package:cochelinea/i18n.dart';
import 'package:cochelinea/schedule_sheet.dart';
import 'package:cochelinea/sources/source.dart';
import 'package:flutter_test/flutter_test.dart';

/// Places on a road, about 1.1 km apart. In lowercase, the stop across the street.
final _stops = <String, Map>{
  for (final (i, name) in 'ABCDEFGH'.split('').indexed) ...{
    name: {'id': name, 'lat': 41.6 + i * 0.01, 'lon': -4.7},
    name.toLowerCase(): {'id': name.toLowerCase(), 'lat': 41.6 + i * 0.01, 'lon': -4.701},
  },
};

/// Groups routes given as (stops, headsign); the first two are the main ones.
List<List<String>> _group(List<(String, String?)> routes, {int mains = 2}) => [
  for (final g in groupRoutes(
    [
      for (final (i, (way, headsign)) in routes.indexed) {'id': way, 'headsign': headsign, 'is_main': i < mains},
    ],
    stopsByRoute: {for (final (way, _) in routes) way: way.split('')},
    stopById: _stops,
  ))
    [for (final r in g) r['id']],
];

class _Fake implements TransitSource {
  @override
  final String id;
  _Fake(this.id);

  @override
  Future<Catalog> catalog() async => Catalog({
    'operators': [],
    'lines': [
      {'id': '$id:1', 'code': '1', 'name': 'A - D'},
    ],
    'routes': [
      for (final (i, (way, headsign)) in [('ABCD', 'D'), ('dcba', 'A'), ('ABC', 'C')].indexed)
        {'id': '$id:$way', 'line_id': '$id:1', 'public_id': '$i', 'is_main': i < 2, 'name': way, 'headsign': headsign},
    ],
    'stops': [
      for (final s in _stops.values) {...s, 'name': s['id']},
    ],
    'route_stops': {
      for (final way in ['ABCD', 'dcba', 'ABC']) '$id:$way': way.split(''),
    },
  });

  @override
  Future<DayTrips> trips(String routeId, DateTime day) async {
    if (day.day == 3 && routeId.endsWith(':ABC')) throw Exception('down');
    return DayTrips([
      for (final hour in routeId.endsWith(':ABC') ? [9] : [8, 10])
        Trip(id: '$routeId-$hour', departure: DateTime(day.year, day.month, day.day, hour)),
    ], published: day.day != 2);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('grouping', () {
    test('by the order of the stops, also on the other side of the street', () {
      expect(_group([('ABCD', null), ('dcba', null), ('ACD', null), ('dba', null)]), [
        ['ABCD', 'ACD'],
        ['dcba', 'dba'],
      ]);
    });

    test('partial routes go with their way', () {
      expect(_group([('ABCDE', null), ('edcba', null), ('AB', null), ('CDE', null), ('ba', null)]), [
        ['ABCDE', 'AB', 'CDE'],
        ['edcba', 'ba'],
      ]);
    });

    test('a single common stop does not join routes: they can arrive from opposite sides', () {
      expect(_group([('ABD', null), ('dba', null), ('GD', null), ('dg', null)]), [
        ['ABD'],
        ['dba'],
        ['GD'],
        ['dg'],
      ]);
    });

    test('the directions do not need to include the first route', () {
      expect(_group([('DE', null), ('ABCD', null), ('dcba', null), ('BCD', null)]), [
        ['ABCD', 'BCD'],
        ['dcba'],
        ['DE'],
      ]);
    });

    test('the routes left go together if they agree, and the main one is always the first', () {
      expect(_group([('ABC', null), ('FGH', null), ('cba', null), ('FH', null)], mains: 1), [
        ['ABC'],
        ['cba'],
        ['FGH', 'FH'],
      ]);
      // The main one of the way back is not opposite to the first route, but to another one.
      expect(_group([('ABCD', null), ('fedc', null), ('dcba', null), ('CDEF', null)]), [
        ['ABCD', 'CDEF'],
        ['fedc', 'dcba'],
      ]);
    });

    test('a headsign with the origin of the route is a mistake', () {
      expect(
        [
          for (final g in groupRoutes(
            [
              {'id': 'ABCD', 'name': 'AVILA-TORO', 'headsign': 'TORO', 'is_main': true},
              {'id': 'dcba', 'name': 'TORO-AVILA', 'headsign': 'AVILA', 'is_main': true},
              {'id': 'dba', 'name': 'TORO-AVILA (B)', 'headsign': 'TORO', 'is_main': false},
            ],
            stopsByRoute: {
              for (final way in ['ABCD', 'dcba', 'dba']) way: way.split(''),
            },
            stopById: _stops,
          ))
            [for (final r in g) r['id']],
        ],
        [
          ['ABCD'],
          ['dcba', 'dba'],
        ],
      );
    });

    test('a circular route stays alone', () {
      expect(_group([('ABCD', null), ('dcba', null), ('ABCDcba', null)]), [
        ['ABCD'],
        ['dcba'],
        ['ABCDcba'],
      ]);
    });

    test('a headsign of the opposite way leaves the route alone', () {
      expect(_group([('ABCD', 'Ávila'), ('dcba', 'Toro'), ('ABC', 'TORO'), ('BCD', 'AVILA')]), [
        ['ABCD', 'BCD'],
        ['dcba'],
        ['ABC'],
      ]);
    });

    test('two main routes are not joined without an opposite one', () {
      expect(_group([('ABCD', null), ('ABC', null)]), [
        ['ABCD'],
        ['ABC'],
      ]);
      expect(_group([('ABCD', null), ('ABC', null)], mains: 1), [
        ['ABCD', 'ABC'],
      ]);
    });

    test('without stops in common, or without stops, nothing is joined', () {
      expect(_group([('ABC', null), ('FGH', null), ('', null)], mains: 1), [
        ['ABC'],
        ['FGH'],
        [''],
      ]);
      expect(_group([]), isEmpty);
      expect(_group([('ABC', null)]), [
        ['ABC'],
      ]);
    });
  });

  group('names', () {
    Map route(String name, String? headsign) => {'name': name, 'headsign': headsign};

    test('are where each one goes', () {
      expect(
        directionNames('', [
          [route('1A', 'PALENCIA'), route('1B', 'DUEÑAS')],
          [route('2', 'VALLADOLID')],
        ]),
        ['PALENCIA', 'VALLADOLID'],
      );
    });

    test('are the ones of the route that goes as far as the line', () {
      // By headsign, skipping the one that is the origin of its route.
      expect(
        directionNames('OLMO - SABERO, POR MODINO', [
          [
            route('GRADEFES-CISTIERNA', 'CISTIERNA'),
            route('OLMO-CISTIERNA', 'OLMO'),
            route('OLMO-SABERO', 'SABERO - IGLESIA'),
          ],
          [route('SABERO-GRADEFES', 'GRADEFES'), route('SABERO-OLMO', 'OLMO DE LA GUAREÑA')],
        ]),
        ['SABERO - IGLESIA', 'OLMO DE LA GUAREÑA'],
      );
      // Not with the headsign of the place the others come from, nor one that repeats a name.
      expect(
        directionNames('EL BARCO - SALAMANCA', [
          [route('EL BARCO-ALBA', 'ALBA'), route('SALAMANCA-EL BARCO', 'EL BARCO')],
          [route('SALAMANCA-EL BARCO', 'EL BARCO')],
        ]),
        ['ALBA', 'EL BARCO'],
      );
      expect(
        directionNames('OLMO - TORO', [
          [route('OLMO-TORO', 'TORO')],
          [route('CIRCULAR', 'VALSECA'), route('CIRCULAR', 'TORO')],
        ]),
        ['TORO', 'VALSECA'],
      );
      // By name.
      expect(
        directionNames('VALLADOLID - GUARDO', [
          [route('GUARDO-VALLADOLID', null), route('GUARDO-RIOSECO', null)],
          [route('RIOSECO-GUARDO', null), route('VALLADOLID-GUARDO', null)],
        ]),
        ['GUARDO-VALLADOLID', 'VALLADOLID-GUARDO'],
      );
    });

    test('are the ones of the routes if that is missing, repeated, or there are no variants', () {
      for (final (one, other) in [('SORIA', null), ('SORIA', 'Soria'), ('SORIA', ' ')]) {
        expect(
          directionNames('', [
            [route('1A', one), route('1B', one)],
            [route('2', other)],
          ]),
          ['1A', '2'],
        );
      }
      expect(
        directionNames('', [
          [route('1', 'SORIA')],
          [route('2', 'ÁVILA')],
        ]),
        ['1', '2'],
      );
    });
  });

  group('Api', () {
    final original = Sources.all;
    tearDown(() => Sources.all = original);

    Future<List<List<String>>> directions(String source) async {
      Sources.all = [_Fake(source)];
      return [
        for (final d in await Api.directions('$source:1')) [d.name, for (final r in d.routes) r.name],
      ];
    }

    test('only groups the routes of Buscyl', () async {
      expect(await directions('buscyl'), [
        ['D', 'ABCD', 'ABC'],
        ['A', 'dcba'],
      ]);
      expect(await directions('city'), [
        ['ABCD', 'ABCD'],
        ['dcba', 'dcba'],
        ['ABC', 'ABC'],
      ]);
    });

    test('the trips of a direction are the ones of all its routes, by time', () async {
      Sources.all = [_Fake('buscyl')];
      final direction = (await Api.directions('buscyl:1')).first;
      final day = await Api.directionTrips(direction, DateTime(2027, 1, 1));
      expect(day.published, true);
      expect(
        [for (final (route, trip) in day.trips) (route.name, trip.departure.hour)],
        [('ABCD', 8), ('ABC', 9), ('ABCD', 10)],
      );
      expect((await Api.directionTrips(direction, DateTime(2027, 1, 2))).published, false);
      // Not a timetable without the trips of the route that failed.
      await expectLater(Api.directionTrips(direction, DateTime(2027, 1, 3)), throwsException);
    });
  });

  test('routes with the same name are told apart by their stops', () {
    final language = lang.value;
    addTearDown(() => lang.value = language);
    lang.value = 'es';
    BusRoute route(String id, String name, int stops) => BusRoute({'id': id, 'name': name}, stopCount: stops);
    final a = route('a', 'UNI 1', 7), b = route('b', 'UNI 3', 8), c = route('c', 'UNI 1', 9);
    List<String> labels(List<BusRoute> routes) => [for (final r in routes) routeLabel(Direction('', routes), r)];
    expect(labels([a, b]), ['UNI 1', 'UNI 3']);
    expect(labels([a, c]), ['7 paradas', '9 paradas']);
    expect(labels([a, b, c]), ['UNI 1, 7 paradas', 'UNI 3', 'UNI 1, 9 paradas']);
  });
}
