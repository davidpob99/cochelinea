// Converts Renfe's open data into the files the app downloads (see build_gtfs.dart), only with
// the Cercanías, Proximidad, Regional and Avant trains that stop in Castilla y León.
//
// dart run tool/build_renfe.dart <output folder> [<Cercanías zip> <long distance zip> <stations csv>]
import 'dart:convert';

import 'package:archive/archive.dart';

import 'build_gtfs.dart';

const _cercanias = 'https://ssl.renfe.com/ftransit/Fichero_CER_FOMENTO/fomento_transit.zip';
const _longDistance = 'https://ssl.renfe.com/gtransit/Fichero_AV_LD/google_transit.zip';
const _stations = 'https://ssl.renfe.com/ftransit/Fichero_estaciones/estaciones.csv';

/// Cercanías network of León, the only one in the region.
const _leon = '47';

/// Fastest trains included are Avant (250 km/h).
const _maxSpeed = 270;

const _provinces = {
  'avila': '5',
  'burgos': '9',
  'leon': '24',
  'palencia': '34',
  'salamanca': '37',
  'segovia': '40',
  'soria': '42',
  'valladolid': '47',
  'zamora': '49',
};

/// Purple of its brand, as in lib/sources/gtfs_source.dart. Only Cercanías has its own color.
const _purple = '7A1F6B';

typedef _Product = ({String code, String name, String color});
const _cercaniasProduct = (code: 'C', name: 'Cercanías', color: 'D7001E');
const _proximidad = (code: 'PR', name: 'Proximidad', color: _purple);
const _regional = (code: 'R', name: 'Regional', color: _purple);
const _avant = (code: 'AV', name: 'Avant', color: _purple);

Future<void> main(List<String> args) async {
  final sources = args.length > 1 ? args.sublist(1) : const [_cercanias, _longDistance, _stations];
  final [cercanias, longDistance, stations] = await Future.wait(sources.map(fetch));
  publish(buildRenfe(readCercanias(cercanias), readGtfs(longDistance), readProvinces(stations)), args.first);
}

/// Tables of the Cercanías zip, only with León's trips: all of them take gigabytes of memory.
Map<String, List<Row>> readCercanias(List<int> zip) {
  final files = {for (final f in ZipDecoder().decodeBytes(zip)) f.name: f};
  List<Row> table(String name, [bool Function(String first)? keep]) {
    final bytes = files['$name.txt']!.content as List<int>;
    return parseTable(keep == null ? utf8.decode(bytes, allowMalformed: true) : keepRows(bytes, keep));
  }

  final trips = table('trips', (route) => route.startsWith('${_leon}T'));
  final ids = {for (final t in trips) t['trip_id']};
  return {
    for (final name in ['routes', 'stops', 'calendar']) name: table(name),
    'trips': trips,
    'stop_times': table('stop_times', ids.contains),
    'shapes': table('shapes', (shape) => shape.startsWith('${_leon}_')),
  };
}

/// Header and rows of a CSV whose first field passes [keep].
String keepRows(List<int> csv, bool Function(String first) keep) {
  const newline = 10, comma = 44;
  final out = StringBuffer();
  for (var start = 0; start < csv.length;) {
    var end = csv.indexOf(newline, start);
    if (end < 0) end = csv.length;
    final field = csv.indexOf(comma, start);
    if (start == 0 || (field >= 0 && field < end && keep(String.fromCharCodes(csv, start, field).trim()))) {
      out.writeln(utf8.decode(csv.sublist(start, end), allowMalformed: true).trimRight());
    }
    start = end + 1;
  }
  return out.toString();
}

/// Province id by station, only for those in the region.
Map<String, String> readProvinces(List<int> csv) {
  String text;
  try {
    text = utf8.decode(csv);
  } on FormatException {
    text = latin1.decode(csv);
  }
  final rows = [
    for (final line in const LineSplitter().convert(text))
      [for (final m in RegExp('"([^"]*)"').allMatches(line)) m[1]!.trim()],
  ];
  final code = rows.first.indexOf('CODIGO'), province = rows.first.indexOf('PROVINCIA');
  if (code < 0 || province < 0) throw const FormatException('Unknown columns in the list of stations');
  final out = <String, String>{
    for (final r in rows.skip(1))
      if (r.length > province)
        r[code].padLeft(5, '0'): ?_provinces[r[province].toLowerCase().replaceAll('á', 'a').replaceAll('ó', 'o')],
  };
  if (out.values.toSet().length != _provinces.length) throw const FormatException('Provinces without stations');
  return out;
}

/// The feed calls "Regional" several products; only the end of the route id tells them apart.
/// It is not documented: VRN is the Medina - Valladolid - Palencia corridor, Renfe's Proximidad.
_Product? _productOf(Row route) => switch (route['route_short_name']) {
  'Regional' => route['route_id']!.endsWith('VRN') ? _proximidad : _regional,
  final name? when name.startsWith('AVANT') => _avant,
  _ => null,
};

typedef _Train = ({Row trip, String number, List<Row> times, Set<String> days});

Output buildRenfe(Map<String, List<Row>> cercanias, Map<String, List<Row>> longDistance, Map<String, String> listed) {
  // The list lacks most halts of León's narrow gauge.
  final leonStops = {for (final s in cercanias['stop_times']!) s['stop_id']!};
  String? provinceOf(String stop) => listed[stop] ?? (leonStops.contains(stop) ? _provinces['leon'] : null);

  final stops = {
    for (final feed in [cercanias, longDistance])
      for (final s in feed['stops']!) s['stop_id']!: s,
  };
  final routes = <String, Row>{};
  final trips = <Row>[], stopTimes = <Row>[];
  final services = <String, String>{}; // Its days → id.

  void add(_Train train, Row route, {required String direction}) {
    routes.putIfAbsent(route['route_id']!, () => route);
    final days = train.days.toList()..sort();
    trips.add({
      'route_id': route['route_id']!,
      'direction_id': direction,
      'trip_id': train.trip['trip_id']!,
      'service_id': services.putIfAbsent(days.join(','), () => '${services.length}'),
      'trip_headsign': stops[train.times.last['stop_id']]!['stop_name']!,
      'shape_id': train.trip['shape_id'] ?? '',
    });
    stopTimes.addAll(train.times);
  }

  final leonRoutes = {for (final r in cercanias['routes']!) r['route_id']!: r};
  for (final train in _trains(cercanias, (r) => r['route_id']!.startsWith('${_leon}T'))) {
    // One route per direction: 47T0001C1 "A   -B" and 47T0002C1 "B   -A".
    final raw = leonRoutes[train.trip['route_id']]!;
    final code = raw['route_short_name']!;
    final ends = raw['route_long_name']!.split(RegExp(r'\s{2,}-'));
    final id = cercaniasLine(raw['route_id']!);
    final known = routes[id];
    final name = ends.join(' - ');
    add(train, {
      'route_id': id,
      'agency_id': _cercaniasProduct.code,
      'route_short_name': code,
      'route_long_name': name,
      'route_color': raw['route_color'] ?? _cercaniasProduct.color,
      'route_text_color': raw['route_text_color'] ?? 'FFFFFF',
    }, direction: known == null || known['route_long_name'] == name ? '0' : '1');
  }

  final products = {for (final r in longDistance['routes']!) r['route_id']!: _productOf(r)};
  final regional = _trains(
    longDistance,
    (r) => products[r['route_id']] != null,
  ).where((t) => t.times.any((s) => provinceOf(s['stop_id']!) != null)).toList();
  for (final train in _withoutRepeated(regional)) {
    final product = products[train.trip['route_id']]!;
    final from = train.times.first['stop_id']!, to = train.times.last['stop_id']!;
    final ends = [from, to]..sort();
    add(train, {
      'route_id': '${product.code}-${ends.join('-')}',
      'agency_id': product.code,
      'route_short_name': product.code,
      'route_long_name': [for (final s in ends) stops[s]!['stop_name']].join(' - '),
      'route_color': product.color,
      'route_text_color': 'FFFFFF',
    }, direction: from == ends.first ? '0' : '1');
  }

  final used = {for (final r in routes.values) r['agency_id']};
  return buildGtfs(
    {
      'agency': [
        for (final p in const [_cercaniasProduct, _proximidad, _regional, _avant])
          if (used.contains(p.code)) {'agency_id': p.code, 'agency_name': p.name, 'agency_timezone': 'Europe/Madrid'},
      ],
      'routes': routes.values.toList(),
      'stops': stops.values.toList(),
      'trips': trips,
      'stop_times': stopTimes,
      'calendar_dates': [
        for (final MapEntry(key: days, value: id) in services.entries)
          for (final day in days.split(',')) {'service_id': id, 'date': day.replaceAll('-', ''), 'exception_type': '1'},
      ],
      'shapes': cercanias['shapes']!,
    },
    prefix: 'renfe',
    provinceOf: provinceOf,
    maxSpeed: _maxSpeed,
    groupByCode: false, // All the regional lines are "R".
    longest: true, // Many trains only cover part of the line or skip its halts.
  );
}

/// Line of a Cercanías route: "47T0001C1" and "47T0002C1" are "47C1".
/// Same rule as in lib/sources/renfe_source.dart.
String cercaniasLine(String routeId) => routeId.replaceFirst(RegExp(r'T\d{4}'), '');

/// Trips of the routes that pass [keep], with their stops in order and the days they run.
List<_Train> _trains(Map<String, List<Row>> feed, bool Function(Row route) keep) {
  final routes = {for (final r in feed['routes']!.where(keep)) r['route_id']};
  final trips = [...feed['trips']!.where((t) => routes.contains(t['route_id']))];
  final ids = {for (final t in trips) t['trip_id']}, serviceIds = {for (final t in trips) t['service_id']};

  final times = <String, List<Row>>{};
  for (final s in feed['stop_times']!) {
    // Neither boarding nor getting off: it is not a stop for passengers.
    if (!ids.contains(s['trip_id']) || (s['pickup_type'] == '1' && s['drop_off_type'] == '1')) continue;
    times.putIfAbsent(s['trip_id']!, () => []).add(s);
  }
  bool needed(Row r) => serviceIds.contains(r['service_id']);
  final days = <String, Set<String>>{};
  serviceDays([...feed['calendar']!.where(needed)], [...?feed['calendar_dates']?.where(needed)]).forEach((
    day,
    running,
  ) {
    for (final service in running) {
      days.putIfAbsent(service, () => {}).add(day);
    }
  });

  return [
    for (final t in trips)
      if ((times[t['trip_id']], days[t['service_id']]) case (final stops?, final days?) when stops.length > 1)
        (
          trip: t,
          number: t['trip_short_name'] ?? '',
          times: stops..sort((a, b) => int.parse(a['stop_sequence']!) - int.parse(b['stop_sequence']!)),
          days: days,
        ),
  ];
}

/// A train is sometimes twice on the same day, the second time over part of its way or a few
/// minutes later. The longest one is kept, or the first one in the feed.
List<_Train> _withoutRepeated(List<_Train> trains) {
  final byNumber = <String, List<_Train>>{};
  for (final t in trains) {
    byNumber.putIfAbsent(t.number, () => []).add(t);
  }
  final out = <_Train>[];
  for (final MapEntry(key: number, value: same) in byNumber.entries) {
    final kept = <_Train>[];
    for (final (_, t)
        in same.indexed.toList()..sort((a, b) {
          final longer = b.$2.times.length - a.$2.times.length;
          return longer != 0 ? longer : a.$1 - b.$1;
        })) {
      final stops = {for (final s in t.times) s['stop_id']};
      final days = {...t.days};
      for (final k in number.isEmpty ? const <_Train>[] : kept) {
        if ({for (final s in k.times) s['stop_id']}.containsAll(stops)) days.removeAll(k.days);
      }
      if (days.isNotEmpty) kept.add((trip: t.trip, number: t.number, times: t.times, days: days));
    }
    out.addAll(kept);
  }
  return out;
}
