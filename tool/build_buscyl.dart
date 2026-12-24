// Collects Buscyl's timetables into the compact file the route planner downloads:
//   version.json   {"version": hash}
//   data.json      {"version", "schedule"}, with the schedule as tool/build_gtfs.dart writes it
//   state.json     what has been collected, so that the next run only asks for the rest
//
// Buscyl only answers for one route and one day at a time (about 5,900 requests per day of
// timetable), up to 30 days ahead. It can be stopped and resumed. See tool/publish_buscyl.sh.
//
// dart run tool/build_buscyl.dart <output folder> [days to collect at most]
import 'dart:convert';
import 'dart:io';

import 'package:cochelinea/buscyl.dart';
import 'package:crypto/crypto.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

const horizon = 30;
const _maxAge = Duration(days: 7);

/// Share of a day's routes that may fail without discarding the day.
const _tolerance = 0.02;
const _maxConsecutiveFailures = 40;

/// The requests needed; replaceable in tests.
class BuscylApi {
  const BuscylApi();
  Future<String> version() async => jsonEncode(await Buscyl.version());
  Future<List> lines() => Buscyl.lines();
  Future<List> routes() => Buscyl.routes();
  Future<List> trips(String operatorId, String routeId, String date) => Buscyl.trips(operatorId, routeId, date);
  Future<List> passingTimes(String operatorId, String tripId, String date) async {
    try {
      return await Buscyl.passingTimes(operatorId, tripId, date);
    } catch (e) {
      if ('$e'.contains('HTTP 422')) throw const NoPassingTimes();
      rethrow;
    }
  }
}

/// Buscyl lists the trip but has no times for its stops.
class NoPassingTimes implements Exception {
  const NoPassingTimes();
}

Future<void> main(List<String> args) async {
  final dir = Directory(args.first)..createSync(recursive: true);
  final maxDays = args.length > 1 ? int.parse(args[1]) : horizon + 1;
  final stateFile = File('${dir.path}/state.json');
  final state = stateFile.existsSync() ? jsonDecode(stateFile.readAsStringSync()) as Map<String, dynamic> : newState();

  void save() {
    // Through a temporary file: stopping halfway must not break what was collected.
    void write(String name, Object json) => File('${dir.path}/$name.tmp')
      ..writeAsStringSync(jsonEncode(json))
      ..renameSync('${dir.path}/$name');
    final data = buildData(state);
    write('state.json', state);
    write('data.json', data);
    write('version.json', {'version': data['version']});
  }

  try {
    await collect(const BuscylApi(), state, now: DateTime.now(), maxDays: maxDays, onDay: save, log: stdout.writeln);
    save(); // Also when nothing was collected: past days are gone.
  } catch (e) {
    stderr.writeln('Stopped: $e');
    exit(1);
  }
  exit(0); // The HTTP client keeps connections open.
}

/// days: date → {fetched, version, failed: [route], trips: [[route, template, start]]}
/// templates: key → {version, stops: [stop], offsets: [seconds]}
Map<String, dynamic> newState() => {'days': <String, dynamic>{}, 'templates': <String, dynamic>{}};

tz.Location? _location;
tz.Location get _madrid {
  if (_location == null) tzdata.initializeTimeZones();
  return _location ??= tz.getLocation('Europe/Madrid');
}

String _iso(DateTime d) => d.toIso8601String().substring(0, 10);

/// Instant a day's times count from: noon minus 12 h, as in GTFS.
int dayStart(String date) {
  final [y, m, d] = date.split('-').map(int.parse).toList();
  return tz.TZDateTime(_madrid, y, m, d, 12).millisecondsSinceEpoch ~/ 1000 - 12 * 3600;
}

int _epoch(String iso) => DateTime.parse(iso).millisecondsSinceEpoch ~/ 1000;

/// Days worth asking for, most urgent first: missing, with failures or from another version of
/// the network, and then the ones collected long ago.
List<String> pendingDays(Map days, String version, DateTime now) {
  final local = tz.TZDateTime.from(now, _madrid);
  final all = [for (var i = 0; i <= horizon; i++) _iso(DateTime.utc(local.year, local.month, local.day + i))];
  int priority(String date) {
    final day = days[date];
    if (day == null) return 0;
    if (day['version'] != version || (day['failed'] as List).isNotEmpty) return 1;
    return now.difference(DateTime.parse(day['fetched'])) > _maxAge ? 2 : 3;
  }

  return [
    for (var p = 0; p < 3; p++)
      for (final date in all)
        if (priority(date) == p) date,
  ];
}

Future<void> collect(
  BuscylApi api,
  Map<String, dynamic> state, {
  required DateTime now,
  required int maxDays,
  required void Function() onDay,
  void Function(String)? log,
}) async {
  final Map<String, dynamic> days = state['days'], templates = state['templates'];
  final today = _iso(tz.TZDateTime.from(now, _madrid));
  // Yesterday's trips can go on after midnight.
  final yesterday = _iso(DateTime.parse('${today}T00:00:00Z').subtract(const Duration(days: 1)));
  days.removeWhere((date, _) => date.compareTo(yesterday) < 0);

  final (version, lines, routes) = await (api.version(), api.lines(), api.routes()).wait;
  final operatorOf = {for (final l in lines) l['iIdLinea']: (l['iIdFlota'] as String? ?? '').trim()};
  final operators = <String, String>{
    for (final r in routes)
      if (operatorOf[r['iIdLinea']] case final String o when o.isNotEmpty) r['iIdLineaTrayecto']: o,
  };
  if (operators.isEmpty) throw const FormatException('Buscyl has no routes');

  for (final date in pendingDays(days, version, now).take(maxDays)) {
    final clock = Stopwatch()..start();
    final day = await _collectDay(api, date, operators, templates, version, previous: days[date], now: now);
    days[date] = day;
    // Templates no longer in use would pile up.
    final used = {
      for (final d in days.values)
        for (final t in d['trips']) t[1],
    };
    templates.removeWhere((key, _) => !used.contains(key));
    onDay();
    log?.call(
      '$date: ${day['trips'].length} trips, ${day['failed'].length} failed routes, '
      '${templates.length} templates, ${clock.elapsed.inSeconds} s',
    );
  }
}

Future<Map<String, dynamic>> _collectDay(
  BuscylApi api,
  String date,
  Map<String, String> operators,
  Map<String, dynamic> templates,
  String version, {
  required Map? previous,
  required DateTime now,
}) async {
  final start = dayStart(date);
  var consecutive = 0;
  final fetching = <String, Future<void>>{};

  Future<void> template(String key, String operatorId, Map trip) => fetching[key] ??= () async {
    if (templates[key]?['version'] == version) return;
    final List times;
    try {
      times = await api.passingTimes(operatorId, trip['iIdExpedicion'], date);
    } on NoPassingTimes {
      // Buscyl does not have them and will not: buildData leaves the trip out.
      templates[key] = {'version': version, 'stops': [], 'offsets': []};
      return;
    }
    times.sort((a, b) => (a['iOrden'] as num).compareTo(b['iOrden'] as num));
    final departure = _epoch(trip['dtHora']);
    templates[key] = {
      'version': version,
      'stops': [for (final p in times) p['iIdParada']],
      'offsets': [for (final p in times) _epoch(p['dtHora']) - departure],
    };
  }();

  Future<List<List>?> route(String routeId, String operatorId) async {
    // The API is down: the rest of the queue would only make it worse.
    if (consecutive >= _maxConsecutiveFailures) return null;
    try {
      final trips = <List>[];
      for (final t in await api.trips(operatorId, routeId, date)) {
        final departure = _epoch(t['dtHora']);
        final arrival = t['dtHoraLlegada'] == null ? null : _epoch(t['dtHoraLlegada']);
        // Trips of a template take the same time at each stop if they last the same, but for a
        // few: the ones leaving at the same time on other days do.
        final key = t['iIdPlantilla'] == null
            ? t['iIdExpedicion'] as String
            : '${t['iIdPlantilla']}|${arrival == null ? '' : arrival - departure}|${departure - start}';
        await template(key, operatorId, t);
        trips.add([routeId, key, departure - start]);
      }
      consecutive = 0;
      return trips;
    } catch (_) {
      consecutive++;
      fetching.clear(); // A failed template can be asked for again.
      return null;
    }
  }

  Future<(List<List>, List<String>)> all(Iterable<String> routeIds) async {
    final trips = <List>[], failed = <String>[];
    await Future.wait([
      for (final id in routeIds)
        route(id, operators[id]!).then((found) => found == null ? failed.add(id) : trips.addAll(found)),
    ]);
    return (trips, failed);
  }

  var (trips, failed) = await all(operators.keys);
  if (failed.isNotEmpty && consecutive < _maxConsecutiveFailures) {
    final (more, still) = await all(failed);
    trips.addAll(more);
    failed = still;
  }
  if (consecutive >= _maxConsecutiveFailures) throw Exception('Buscyl is not answering ($date)');
  if (failed.length > operators.length * _tolerance) {
    throw Exception('${failed.length} of ${operators.length} routes failed on $date');
  }
  // What failed is not "no service": keep what was known.
  final failedSet = failed.toSet();
  for (final List t in previous?['trips'] ?? const []) {
    if (failedSet.contains(t[0]) && templates.containsKey(t[1])) trips.add(t);
  }
  return {'fetched': now.toUtc().toIso8601String(), 'version': version, 'failed': failed, 'trips': trips};
}

/// The timetable in the shape GtfsSchedule reads. Trips that only differ in their dates are one.
Map<String, dynamic> buildData(Map<String, dynamic> state) {
  final Map days = state['days'], templates = state['templates'];
  final dates = [...days.keys.cast<String>()]..sort();
  final datesOf = <(String, String, int), Set<int>>{};
  for (final (i, date) in dates.indexed) {
    for (final [String route, String template, int start] in days[date]['trips']) {
      if ((templates[template]['stops'] as List).length < 2) continue;
      datesOf.putIfAbsent((route, template, start), () => {}).add(i);
    }
  }

  int indexIn(Map<String, int> index, List list, Object value) => index.putIfAbsent(jsonEncode(value), () {
    list.add(value);
    return list.length - 1;
  });
  final patternIndex = <String, int>{}, profileIndex = <String, int>{}, serviceIndex = <String, int>{};
  final patterns = <Object>[], profiles = <Object>[], services = <Object>[], trips = <List>[];

  final keys = datesOf.keys.toList()
    ..sort((a, b) {
      final route = a.$1.compareTo(b.$1);
      if (route != 0) return route;
      return a.$3 != b.$3 ? a.$3 - b.$3 : a.$2.compareTo(b.$2);
    });
  final seen = <(int, int, int)>{};
  for (final key in keys) {
    final (route, template, start) = key;
    final List stops = templates[template]['stops'], offsets = templates[template]['offsets'];
    final pattern = indexIn(patternIndex, patterns, {
      'route': route,
      'headsign': null,
      'stops': stops,
      'seqs': [for (var i = 0; i < stops.length; i++) i],
    });
    final profile = indexIn(profileIndex, profiles, [pattern, offsets]);
    final service = indexIn(serviceIndex, services, datesOf[key]!.toList()..sort());
    if (seen.add((service, profile, start))) trips.add(['${trips.length}', service, profile, start]);
  }

  final schedule = {
    'days': {for (final date in dates) date: dayStart(date)},
    'services': {
      for (final (i, date) in dates.indexed)
        date: [
          for (final (s, on) in services.indexed)
            if ((on as List).contains(i)) s,
        ],
    },
    'patterns': patterns,
    'profiles': profiles,
    'trips': trips,
  };
  return {'version': sha1.convert(utf8.encode(jsonEncode(schedule))).toString().substring(0, 12), 'schedule': schedule};
}
