// Converts a GTFS zip into the compact files the app downloads:
//   version.json          {"version": hash}
//   data.json             catalog (same shape as lib/catalog.dart expects) + timetable
//   shapes/<shape>.json   [[lon, lat], ...] of each route
//
// dart run tool/build_gtfs.dart <zip path or URL> <output folder> <id prefix> <province id> [--merge-days] [--alsa]
//
// --merge-days: for feeds that repeat each trip with another id every day. It drops the trip
// ids, so it does not suit operators with GTFS Realtime.
// --alsa: takes from ALSA's national feed the city lines that tool/alsa.dart lists for the id prefix.
// --palbus-siri: gives each stop the live reference PALBUS (Palencia) knows it by. See palbus_siri.dart.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:csv/csv.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'alsa.dart';
import 'palbus_siri.dart';

typedef Row = Map<String, String>;
typedef Output = ({Map<String, dynamic> data, Map<String, List<List<double>>> shapes});

Future<void> main(List<String> args) async {
  final mergeDays = args.contains('--merge-days');
  final [source, out, prefix, province] = [...args.where((a) => !a.startsWith('--'))];
  var gtfs = readGtfs(await fetch(source));
  if (args.contains('--alsa')) gtfs = selectAlsa(gtfs, prefix);
  final result = buildGtfs(gtfs, prefix: prefix, provinceOf: (_) => province, mergeDays: mergeDays);
  if (args.contains('--palbus-siri')) await addPalbusCodes(result);
  publish(result, out);
}

/// Writes the files the app downloads, only if the feed is good.
void publish(Output result, String out) {
  validate(result.data, DateTime.now());
  final dir = Directory(out);
  Directory('${dir.path}/shapes').createSync(recursive: true);
  File('${dir.path}/data.json').writeAsStringSync(jsonEncode(result.data));
  File('${dir.path}/version.json').writeAsStringSync(jsonEncode({'version': result.data['version']}));
  result.shapes.forEach((id, points) => File('${dir.path}/shapes/$id.json').writeAsStringSync(jsonEncode(points)));

  final schedule = result.data['schedule'];
  stdout.writeln(
    '${result.data['lines'].length} lines, ${result.data['stops'].length} stops, '
    '${schedule['trips'].length} trips, ${schedule['days'].length} days, ${result.shapes.length} shapes, '
    'version ${result.data['version']}',
  );
}

/// Content of a file or a URL.
Future<List<int>> fetch(String source) =>
    source.startsWith('http') ? _download(Uri.parse(source)) : File(source).readAsBytes();

Future<List<int>> _download(Uri uri) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 30);
  try {
    final res = await (await client.getUrl(uri)).close().timeout(const Duration(seconds: 60));
    if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode} from $uri');
    return await res.expand((chunk) => chunk).toList().timeout(const Duration(minutes: 2));
  } finally {
    client.close(force: true);
  }
}

/// Rows of each table in the zip, by file name without extension.
Map<String, List<Row>> readGtfs(List<int> zip) => {
  for (final f in ZipDecoder().decodeBytes(zip))
    if (f.name.endsWith('.txt'))
      f.name.substring(0, f.name.length - 4): parseTable(utf8.decode(f.content, allowMalformed: true)),
};

List<Row> parseTable(String text) {
  final rows = Csv(autoDetect: false).decode(text.startsWith('\uFEFF') ? text.substring(1) : text);
  if (rows.isEmpty) return [];
  final header = [for (final h in rows.first) '$h'.trim()];
  return [
    for (final r in rows.skip(1))
      if (r.length > 1) {for (var i = 0; i < header.length && i < r.length; i++) header[i]: '${r[i]}'.trim()},
  ];
}

int _seconds(String time) {
  final [h, m, s] = time.split(':').map(int.parse).toList();
  return h * 3600 + m * 60 + s;
}

String _iso(String yyyymmdd) => '${yyyymmdd.substring(0, 4)}-${yyyymmdd.substring(4, 6)}-${yyyymmdd.substring(6)}';

DateTime _date(String yyyymmdd) => DateTime.parse('${_iso(yyyymmdd)}T00:00:00Z');

String? _text(String? s) => s == null || s.isEmpty ? null : s;

/// Public number of a stop: "PA00402" is 402 on the street and on the operator's website.
String? _stopCode(String? s) => _text(s)?.replaceFirstMapped(RegExp(r'^[A-Za-z]+0*(\d+)$'), (m) => m[1]!);

/// Some feeds only have that number at the end of the stop's URL.
String? _codeInUrl(String? url) => RegExp(r'/(\d+)$').firstMatch(url ?? '')?[1];

/// "Garrido (69) > San José (82)" is "Garrido - San José": the numbers are stop codes.
String? _lineName(String? s) => s?.replaceAll(RegExp(r'\s*\(\d+\)?'), '').replaceAll(RegExp(r'\s*>\s*'), ' - ').trim();

/// Most repeated value; the first one seen wins a tie.
T _commonest<T>(Iterable<T> values) {
  final count = <T, int>{};
  for (final v in values) {
    count[v] = (count[v] ?? 0) + 1;
  }
  return count.entries.reduce((a, b) => b.value > a.value ? b : a).key;
}

/// ISO date → ids of the services running that day. The days calendar.txt covers are kept even
/// if nothing runs: there is a timetable, without service.
Map<String, Set<String>> serviceDays(List<Row> calendar, List<Row> exceptions) {
  const weekdays = ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'];
  final days = <String, Set<String>>{};
  for (final c in calendar) {
    final end = _date(c['end_date']!);
    for (var d = _date(c['start_date']!); !d.isAfter(end); d = d.add(const Duration(days: 1))) {
      final services = days.putIfAbsent(d.toIso8601String().substring(0, 10), () => {});
      if (c[weekdays[d.weekday - 1]] == '1') services.add(c['service_id']!);
    }
  }
  final covered = days.keys.toSet();
  for (final e in exceptions) {
    final services = days.putIfAbsent(_iso(e['date']!), () => {});
    e['exception_type'] == '1' ? services.add(e['service_id']!) : services.remove(e['service_id']);
  }
  return days..removeWhere((date, services) => services.isEmpty && !covered.contains(date));
}

/// Joins the trips that only differ in the day: each one gets a service with all its days.
({List<List> trips, Map<String, Set<int>> services}) _mergeDays(List<List> trips, Map<String, Set<int>> services) {
  final datesOf = <int, List<String>>{};
  for (final date in services.keys.toList()..sort()) {
    for (final s in services[date]!) {
      datesOf.putIfAbsent(s, () => []).add(date);
    }
  }
  final merged = <(int, int), Set<String>>{};
  for (final [_, int service, int profile, int start] in trips) {
    merged.putIfAbsent((profile, start), () => {}).addAll(datesOf[service] ?? const []);
  }
  final ids = <String, int>{};
  final out = <List>[], days = {for (final date in services.keys) date: <int>{}};
  merged.forEach((trip, dates) {
    final (profile, start) = trip;
    final service = ids.putIfAbsent((dates.toList()..sort()).join(','), () => ids.length);
    for (final date in dates) {
      days[date]!.add(service);
    }
    out.add(['$profile-$start', service, profile, start]);
  });
  return (trips: out, services: days);
}

/// [provinceOf] tells the province of a stop of the feed, null if it is out of the region. Give
/// [maxSpeed] (km/h) if the vehicles go faster than a bus. A route shows the stops of its
/// commonest trip or, with [longest], of the one with the most stops.
/// Routes with the same number are one line, unless [groupByCode] is false.
Output buildGtfs(
  Map<String, List<Row>> gtfs, {
  required String prefix,
  required String? Function(String stopId) provinceOf,
  int? maxSpeed,
  bool longest = false,
  bool mergeDays = false,
  bool groupByCode = true,
}) {
  List<Row> table(String name) => gtfs[name] ?? const [];
  String id(String? raw) => '$prefix:$raw';

  final timesByTrip = <String, List<Row>>{};
  for (final s in table('stop_times')) {
    timesByTrip.putIfAbsent(s['trip_id']!, () => []).add(s);
  }

  // Some feeds have a route for each variant of a line: those with the same number are one line.
  final variants = <String, List<Row>>{}; // by the id of the first one, which is the line's
  final lineOf = <String, String>{};
  final firstOf = <(String?, String), String>{};
  for (final r in table('routes')) {
    final routeId = r['route_id']!, code = groupByCode ? _text(r['route_short_name']) : null;
    final line = code == null ? routeId : firstOf.putIfAbsent((r['agency_id'], code), () => routeId);
    lineOf[routeId] = line;
    variants.putIfAbsent(line, () => []).add(r);
  }

  final services = <String, int>{};
  final patterns = <String, int>{}, profiles = <String, int>{};
  final patternJson = <Map>[], profileJson = <List>[], tripJson = <List>[];
  final tripsByRoute = <String, List<(Row, int)>>{}; // each trip with its pattern

  for (final t in table('trips')) {
    final times = timesByTrip[t['trip_id']];
    if (times == null || times.length < 2) continue;
    times.sort((a, b) => int.parse(a['stop_sequence']!) - int.parse(b['stop_sequence']!));
    final routeId = id('${t['route_id']}-${_text(t['direction_id']) ?? '0'}');

    // Neither boarding at the last stop nor getting off at the first one needs to be said.
    final noBoard = [
      for (var i = 0; i < times.length - 1; i++)
        if (times[i]['pickup_type'] == '1') i,
    ];
    final noAlight = [
      for (var i = 1; i < times.length; i++)
        if (times[i]['drop_off_type'] == '1') i,
    ];
    final pattern = {
      'route': routeId,
      'headsign': _text(t['trip_headsign']),
      'stops': [for (final s in times) id(s['stop_id'])],
      'seqs': [for (final s in times) int.parse(s['stop_sequence']!)],
      if (noBoard.isNotEmpty) 'no_board': noBoard,
      if (noAlight.isNotEmpty) 'no_alight': noAlight,
    };
    final p = patterns.putIfAbsent(jsonEncode(pattern), () {
      patternJson.add(pattern);
      return patternJson.length - 1;
    });

    final seconds = [for (final s in times) _seconds(_text(s['departure_time']) ?? s['arrival_time']!)];
    final profile = [
      p,
      [for (final s in seconds) s - seconds.first],
    ];
    final f = profiles.putIfAbsent(jsonEncode(profile), () {
      profileJson.add(profile);
      return profileJson.length - 1;
    });

    final service = services.putIfAbsent(t['service_id']!, () => services.length);
    tripJson.add([t['trip_id'], service, f, seconds.first]);
    tripsByRoute.putIfAbsent(routeId, () => []).add((t, p));
  }

  final usedStops = {for (final p in patternJson) ...p['stops'] as List<String>};
  final routes = <Map>[];
  final busiest = <String, int>{}; // trips of each line's busiest route
  for (final trips in tripsByRoute.values) {
    final line = lineOf[trips.first.$1['route_id']]!;
    if (trips.length > (busiest[line] ?? 0)) busiest[line] = trips.length;
  }
  final routeStops = <String, List<String>>{}, variantStops = <String, List<String>>{};
  tripsByRoute.forEach((routeId, trips) {
    int length(int pattern) => (patternJson[pattern]['stops'] as List).length;
    final most = trips.map((t) => length(t.$2)).reduce(max);
    final main = _commonest(trips.map((t) => t.$2).where((p) => !longest || length(p) == most));
    final stops = patternJson[main]['stops'] as List<String>;
    final headsign = _commonest(trips.where((t) => !longest || t.$2 == main).map((t) => t.$1['trip_headsign'] ?? ''));
    final rawId = trips.first.$1['route_id']!, line = lineOf[rawId]!;
    // Several variants can have the same headsign: their own name tells them apart.
    final variant = variants[line]!.length > 1 ? variants[line]!.firstWhere((r) => r['route_id'] == rawId) : null;
    routes.add({
      'id': routeId,
      'line_id': id(line),
      'public_id': variant == null ? routeId.substring(routeId.lastIndexOf('-') + 1) : rawId,
      'name': _text(_lineName(variant?['route_long_name'])) ?? headsign,
      'headsign': headsign,
      'is_main': variant == null || trips.length * 2 >= busiest[line]!,
      'shape': _text(_commonest(trips.where((t) => t.$2 == main).map((t) => t.$1['shape_id'] ?? ''))),
    });
    routeStops[routeId] = stops;
    final extra = {for (final t in trips) ...patternJson[t.$2]['stops'] as List<String>}.difference(stops.toSet());
    if (extra.isNotEmpty) variantStops[routeId] = extra.toList();
  });

  final timezone = _text(table('agency').firstOrNull?['agency_timezone']) ?? 'Europe/Madrid';
  tzdata.initializeTimeZones();
  final location = tz.getLocation(timezone);
  final days = serviceDays(table('calendar'), table('calendar_dates'));
  var trips = tripJson;
  var servicesOn = {
    for (final date in days.keys) date: {for (final s in days[date]!) ?services[s]},
  };
  if (mergeDays) (:trips, services: servicesOn) = _mergeDays(trips, servicesOn);

  final data = <String, dynamic>{
    'operators': [
      for (final a in table('agency')) {'id': id(a['agency_id']), 'name': a['agency_name']},
    ],
    'lines': [
      for (final MapEntry(key: line, value: [r, ...others]) in variants.entries)
        // A line split into variants may have none running now.
        if (others.isEmpty || busiest.containsKey(line))
          {
            'id': id(line),
            'code': _text(r['route_short_name']) ?? r['route_id'],
            'name': _lineName(r['route_long_name']),
            'color': _text(r['route_color'])?.toUpperCase(),
            'text_color': _text(r['route_text_color'])?.toUpperCase(),
            'operator_id': id(r['agency_id']),
          },
    ],
    'routes': routes,
    'stops': [
      for (final s in table('stops'))
        if (usedStops.contains(id(s['stop_id'])))
          {
            'id': id(s['stop_id']),
            'code': _stopCode(s['stop_code']) ?? _codeInUrl(s['stop_url']),
            'name': s['stop_name'],
            'lat': double.parse(double.parse(s['stop_lat']!).toStringAsFixed(6)),
            'lon': double.parse(double.parse(s['stop_lon']!).toStringAsFixed(6)),
            'province_id': provinceOf(s['stop_id']!),
          },
    ],
    'route_stops': routeStops,
    'variant_stops': variantStops,
    'schedule': {
      // GTFS times count from noon minus 12 h, which is not midnight on DST changes.
      'days': {
        for (final date in days.keys.toList()..sort())
          date: () {
            final [y, m, d] = date.split('-').map(int.parse).toList();
            return tz.TZDateTime(location, y, m, d, 12).millisecondsSinceEpoch ~/ 1000 - 12 * 3600;
          }(),
      },
      'services': {for (final date in days.keys.toList()..sort()) date: servicesOn[date]!.toList()..sort()},
      'patterns': patternJson,
      'profiles': profileJson,
      'trips': trips,
      'max_speed': ?maxSpeed,
    },
  };
  final shapeIds = {for (final r in routes) ?r['shape'] as String?};
  final points = <String, List<(int, double, double)>>{};
  for (final s in table('shapes')) {
    if (!shapeIds.contains(s['shape_id'])) continue;
    points.putIfAbsent(s['shape_id']!, () => []).add((
      int.parse(s['shape_pt_sequence']!),
      double.parse(double.parse(s['shape_pt_lon']!).toStringAsFixed(5)),
      double.parse(double.parse(s['shape_pt_lat']!).toStringAsFixed(5)),
    ));
  }
  final shapes = {
    for (final e in points.entries)
      e.key: [
        for (final p in e.value..sort((a, b) => a.$1 - b.$1)) [p.$2, p.$3],
      ],
  };
  data['version'] = sha1.convert(utf8.encode(jsonEncode([data, shapes]))).toString().substring(0, 12);
  return (data: data, shapes: shapes);
}

/// Throws if the feed is not good enough to replace the published one.
void validate(Map<String, dynamic> data, DateTime now) {
  final schedule = data['schedule'];
  for (final (name, value) in [
    ('operators', data['operators']),
    ('lines', data['lines']),
    ('routes', data['routes']),
    ('stops', data['stops']),
    ('trips', schedule['trips']),
  ]) {
    if ((value as List).isEmpty) throw FormatException('The feed has no $name');
  }
  final today = now.toIso8601String().substring(0, 10);
  final services = schedule['services'] as Map;
  if (!services.entries.any((e) => (e.key as String).compareTo(today) >= 0 && (e.value as List).isNotEmpty)) {
    throw const FormatException('The timetable has expired');
  }
}
