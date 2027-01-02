// Collects Buscyl's timetables into the compact file the route planner downloads:
//   version.json      {"version": hash, "catalog": hash}
//   data.json         {"version", "schedule"}, with the schedule as tool/build_gtfs.dart writes it
//   catalog.json.gz   operators, lines, routes, stops... as Buscyl gives them
//   state.json        what has been collected, so that the next run only asks for the rest
//
// Buscyl only answers for one route and one day at a time, up to 30 days ahead: asking for
// everything takes 181,000 requests, and two thirds come back empty. So each date is checked
// when it is some days away (see [checks]), mostly for the routes that run on it. It is meant to
// run every night; what one run leaves undone, the next one does. See tool/publish_buscyl.sh.
//
// dart run tool/build_buscyl.dart <output folder> [days to collect at most]
//   RATE=3                 requests per second
//   MAX_REQUESTS=30000     requests per day
//   BUSCYL_USER_AGENT=...  how to introduce itself
//
// Exit status: 0, all right; 1, stopped by an error (what was collected until then is good);
// 2, finished, but something needs attention.
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cochelinea/buscyl.dart';
import 'package:crypto/crypto.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

const horizon = 30;

/// How many days before a date it is checked. In [fullChecks], every route; in the others, only
/// the ones that had service. At most 7 days go by between checks.
const checks = [30, 23, 16, 9, 2];
const fullChecks = [30, 9];

/// Passing times are asked for again after these days.
const _templateDays = 7;

/// Share of the routes skipped for having no service that are asked for anyway, to measure how
/// much skipping them misses.
const auditShare = 0.01;
const _auditLimit = 0.02, _auditNights = 30, _auditMinimum = 500;

/// Share of the routes that may fail without discarding the day.
const _tolerance = 0.02;
const _maxConsecutiveFailures = 40;
const _workers = 4;

/// The requests needed; replaceable in tests.
class BuscylApi {
  const BuscylApi();
  Future<List> lines() => Buscyl.lines();
  Future<List> routes() => Buscyl.routes();

  /// The rest of the catalog.
  Future<Map<String, List>> places() async => {
    'operators': await Buscyl.operators(),
    'provinces': await Buscyl.provinces(),
    'municipalities': await Buscyl.municipalities(),
    'stops': await Buscyl.stops(),
    'route_stops': await Buscyl.routeStops(),
  };
  Future<List> trips(String operatorId, String routeId, String date) => Buscyl.trips(operatorId, routeId, date);
  Future<List> passingTimes(String operatorId, String tripId, String date) async {
    try {
      return await Buscyl.passingTimes(operatorId, tripId, date);
    } on BuscylException catch (e) {
      if (e.status == 422) throw const NoPassingTimes();
      rethrow;
    }
  }
}

/// Buscyl lists the trip but has no times for its stops.
class NoPassingTimes implements Exception {
  const NoPassingTimes();
}

/// No more requests in this run.
class Stop implements Exception {
  final String reason;
  const Stop(this.reason);
  @override
  String toString() => reason;
}

/// The day's requests are used up: the next run goes on.
class OutOfRequests extends Stop {
  const OutOfRequests() : super('no requests left for today');
}

/// Spaces the requests out and counts them in `state['requests']`.
class Gate {
  final Map<String, dynamic> state;
  final String today;
  final int maxRequests;
  final Duration interval;
  Gate(this.state, this.today, {required this.maxRequests, required double rate})
    : interval = Duration(microseconds: (1e6 / rate).round()) {
    if (state['requests']?['date'] != today) state['requests'] = {'date': today, 'count': 0};
  }

  final _clock = Stopwatch()..start();
  var _next = Duration.zero;
  int get count => state['requests']['count'];

  Future<void> pass() async {
    if (count >= maxRequests) throw const OutOfRequests();
    state['requests']['count']++;
    final wait = _next - _clock.elapsed;
    _next = (wait.isNegative ? _clock.elapsed : _next) + interval;
    if (!wait.isNegative) await Future.delayed(wait);
  }
}

Future<void> main(List<String> args) async {
  final dir = Directory(args.first)..createSync(recursive: true);
  final maxDays = args.length > 1 ? int.parse(args[1]) : horizon + 1;
  final now = DateTime.now();
  final stateFile = File('${dir.path}/state.json');
  final state = upgrade(stateFile.existsSync() ? jsonDecode(stateFile.readAsStringSync()) : newState());

  // Through a temporary file: stopping halfway must not break what was collected.
  void write(String name, List<int> bytes) => File('${dir.path}/$name.tmp')
    ..writeAsBytesSync(bytes)
    ..renameSync('${dir.path}/$name');
  void writeJson(String name, Object json) => write(name, utf8.encode(jsonEncode(json)));
  void save() {
    final data = buildData(state);
    writeJson('state.json', state);
    writeJson('data.json', data);
    writeJson('version.json', {'version': data['version'], 'catalog': ?state['catalog']});
  }

  final env = Platform.environment;
  final gate = Gate(
    state,
    localDay(now),
    maxRequests: int.parse(env['MAX_REQUESTS'] ?? '30000'),
    rate: double.parse(env['RATE'] ?? '3'),
  );
  Buscyl.beforeRequest = gate.pass;
  Buscyl.retriedStatus.remove(429); // Too many requests: stop instead of insisting.
  if (env['BUSCYL_USER_AGENT'] case final agent? when agent.isNotEmpty) Buscyl.headers['User-Agent'] = agent;

  var status = 0;
  try {
    await collect(
      const BuscylApi(),
      state,
      now: now,
      maxDays: maxDays,
      onDay: save,
      onCatalog: (catalog) => write('catalog.json.gz', gzip.encode(utf8.encode(jsonEncode(catalog)))),
      log: stdout.writeln,
      requestsLeft: () => gate.maxRequests - gate.count,
    );
  } on OutOfRequests catch (e) {
    stdout.writeln('Stopped: $e');
  } catch (e) {
    stderr.writeln('Stopped: $e');
    status = 1;
  }
  // Nothing to save if the first run got nothing.
  if ((state['days'] as Map).isNotEmpty) save();
  stdout.writeln('${gate.count} requests today');
  for (final warning in warnings(state, now)) {
    stderr.writeln('Warning: $warning');
    if (status == 0) status = 2;
  }
  exit(status); // The HTTP client keeps connections open.
}

/// days: date → {checked: day, full: day, owed: [route], trips: [[route, template, start]]}
///   `checked` and `full` are when it was last checked, and last checked for every route; `owed`,
///   the routes to ask for whatever those say: they failed, are new or changed on other dates.
/// templates: key → {fetched: day, stops: [stop], offsets: [seconds]}
/// routes: the ones Buscyl had in the last run
/// audit: [[day, asked, found]]
/// catalog: hash of catalog.json.gz; requests: {date, count}
Map<String, dynamic> newState() => {
  'days': <String, dynamic>{},
  'templates': <String, dynamic>{},
  'routes': <dynamic>[],
  'audit': <dynamic>[],
};

/// Reads also what was collected when every day was asked for whole.
Map<String, dynamic> upgrade(Map<String, dynamic> state) {
  if (state['routes'] != null) return state;
  var last = '';
  for (final Map day in state['days'].values) {
    final fetched = localDay(DateTime.parse(day.remove('fetched')));
    if (fetched.compareTo(last) > 0) last = fetched;
    day
      ..remove('version')
      ..['checked'] = fetched
      ..['full'] = fetched
      ..['owed'] = day.remove('failed');
  }
  for (final Map t in state['templates'].values) {
    t
      ..remove('version')
      ..['fetched'] = last;
  }
  return {...newState(), ...state};
}

tz.Location? _location;
tz.Location get _madrid {
  if (_location == null) tzdata.initializeTimeZones();
  return _location ??= tz.getLocation('Europe/Madrid');
}

String _iso(DateTime d) => d.toIso8601String().substring(0, 10);
DateTime _utc(String date) => DateTime.parse('${date}T00:00:00Z');
String addDays(String date, int n) => _iso(_utc(date).add(Duration(days: n)));
int _daysBetween(String from, String to) => _utc(to).difference(_utc(from)).inDays;

/// The day it is in Madrid.
String localDay(DateTime now) => _iso(tz.TZDateTime.from(now, _madrid));

/// Instant a day's times count from: noon minus 12 h, as in GTFS.
int dayStart(String date) {
  final [y, m, d] = date.split('-').map(int.parse).toList();
  return tz.TZDateTime(_madrid, y, m, d, 12).millisecondsSinceEpoch ~/ 1000 - 12 * 3600;
}

int _epoch(String iso) => DateTime.parse(iso).millisecondsSinceEpoch ~/ 1000;

enum Check { none, known, full }

/// What to ask for [date] today, from when it was last checked. A missed check is still due.
Check checkDue(Map? day, String date, String today) {
  if (day == null) return Check.full;
  final left = _daysBetween(today, date);
  String last(List<int> leads) => addDays(date, -leads.where((l) => l >= left).reduce(min));
  if ((day['full'] as String).compareTo(last(fullChecks)) < 0) return Check.full;
  return (day['checked'] as String).compareTo(last(checks)) < 0 ? Check.known : Check.none;
}

/// What somebody should look into, though the data is good.
List<String> warnings(Map state, DateTime now) {
  final today = localDay(now);
  var asked = 0, found = 0;
  for (final [_, int a, int f] in state['audit']) {
    asked += a;
    found += f;
  }
  final missing = [
    for (var i = 0; i <= checks[1]; i++)
      if (!(state['days'] as Map).containsKey(addDays(today, i))) addDays(today, i),
  ];
  return [
    if (asked >= _auditMinimum && found > asked * _auditLimit)
      '$found of $asked routes skipped for having no service did have it',
    if (missing.isNotEmpty) 'no timetable for ${missing.join(', ')}',
  ];
}

/// Hash of the catalog whatever the order of its rows.
String _catalogHash(Map<String, List> catalog) => sha1
    .convert(
      utf8.encode(
        jsonEncode({
          for (final MapEntry(:key, :value) in catalog.entries) key: [for (final row in value) jsonEncode(row)]..sort(),
        }),
      ),
    )
    .toString()
    .substring(0, 12);

Future<void> collect(
  BuscylApi api,
  Map<String, dynamic> state, {
  required DateTime now,
  int maxDays = horizon + 1,
  required void Function() onDay,
  void Function(Map<String, List> catalog)? onCatalog,
  void Function(String)? log,

  /// Requests that can still be made in this run.
  int Function()? requestsLeft,
  Random? random,
}) async {
  final Map<String, dynamic> days = state['days'], templates = state['templates'];
  final rng = random ?? Random();
  final today = localDay(now);
  // Yesterday's trips can go on after midnight.
  final yesterday = addDays(today, -1);
  days.removeWhere((date, _) => date.compareTo(yesterday) < 0);
  final dates = [for (var i = 0; i <= horizon; i++) addDays(today, i)];

  final lines = await _unlessBlocked(api.lines), routes = await _unlessBlocked(api.routes);
  final operatorOf = {for (final l in lines) l['iIdLinea']: (l['iIdFlota'] as String? ?? '').trim()};
  final operators = <String, String>{
    for (final r in routes)
      if (operatorOf[r['iIdLinea']] case final String o when o.isNotEmpty) r['iIdLineaTrayecto']: o,
  };
  final before = {...(state['routes'] as List).cast<String>()};
  if (operators.isEmpty || operators.length < before.length * 0.9) {
    throw FormatException('Buscyl only has ${operators.length} routes; there were ${before.length}');
  }

  void owe(String date, Iterable<String> routeIds) {
    final day = days[date];
    if (day != null) day['owed'] = {...(day['owed'] as List).cast<String>(), ...routeIds}.toList();
  }

  // Routes that are gone, and new ones: nobody has asked for them.
  for (final Map day in days.values) {
    day['trips'] = [
      for (final t in day['trips'])
        if (operators.containsKey(t[0])) t,
    ];
    (day['owed'] as List).removeWhere((r) => !operators.containsKey(r));
  }
  if (before.isNotEmpty) {
    final added = operators.keys.where((r) => !before.contains(r));
    if (added.isNotEmpty) {
      for (final d in dates) {
        owe(d, added);
      }
    }
  }
  state['routes'] = operators.keys.toList();

  if (onCatalog != null) {
    try {
      final catalog = {'lines': lines, 'routes': routes, ...await _unlessBlocked(api.places)};
      if (catalog.entries.where((e) => e.value.isEmpty).firstOrNull case final empty?) {
        throw FormatException('no ${empty.key}');
      }
      final hash = _catalogHash(catalog);
      if (hash != state['catalog']) onCatalog(catalog);
      state['catalog'] = hash;
    } on Stop {
      rethrow;
    } catch (e) {
      log?.call('Catalog not updated: $e'); // The timetables do not need it.
    }
  }

  final asked = <String, Set<String>>{}; // By date, in this run.
  var auditAsked = 0, auditFound = 0;

  /// Asks for some routes on a date and stores the answers. Throws if the run cannot go on.
  Future<void> ask(String date, Set<String> routeIds, {Check check = Check.none, Set<String> audit = const {}}) async {
    final clock = Stopwatch()..start();
    final Map? day = days[date];
    final result = await _askRoutes(api, date, {for (final id in routeIds) id: operators[id]!}, templates, today);
    final found = result.found, failed = result.failed;
    asked.putIfAbsent(date, () => {}).addAll(found.keys);

    final tooMany = failed.length > operators.length * _tolerance;
    // A new day lacking routes would pass for one where they do not run.
    if (day != null || !tooMany) {
      final old = <String, List<List>>{};
      for (final List t in day?['trips'] ?? const []) {
        old.putIfAbsent(t[0], () => []).add(t);
      }
      days[date] = {
        'checked': check == Check.none ? day!['checked'] : today,
        'full': check == Check.full ? today : day!['full'],
        // What failed is not "no service": keep what was known and ask again.
        'owed': [
          ...failed,
          for (final r in day?['owed'] ?? const [])
            if (!routeIds.contains(r)) r,
        ],
        'trips': [
          for (final e in old.entries)
            if (!found.containsKey(e.key)) ...e.value,
          for (final trips in found.values) ...trips,
        ],
      };
      if (day != null) {
        String key(List<List>? trips) => ([for (final t in trips ?? const []) '${t[1]} ${t[2]}']..sort()).join(',');
        final changed = [
          for (final e in found.entries)
            if (key(e.value) != key(old[e.key])) e.key,
        ];
        auditAsked += audit.where(found.containsKey).length;
        auditFound += audit.where((r) => found[r]?.isNotEmpty ?? false).length;
        // A route that changes on a date may also run now on others where it did not.
        if (changed.isNotEmpty) {
          for (final d in dates) {
            final running = {for (final t in days[d]?['trips'] ?? const []) t[0]};
            owe(d, changed.where((r) => !running.contains(r) && !(asked[d]?.contains(r) ?? false)));
          }
        }
      }
      log?.call(
        '$date: ${check.name} check, ${found.length} routes asked for, ${days[date]['trips'].length} trips, '
        '${failed.length} left for later, ${clock.elapsed.inSeconds} s',
      );
    }
    if (result.stop case final stop?) throw stop;
    if (tooMany) throw Exception('${failed.length} of ${routeIds.length} routes failed on $date');
  }

  void finish() {
    if (auditAsked > 0) {
      final List audit = state['audit'];
      audit.add([today, auditAsked, auditFound]);
      if (audit.length > _auditNights) audit.removeRange(0, audit.length - _auditNights);
      log?.call('$auditFound of $auditAsked skipped routes had service');
    }
    // Templates no longer in use would pile up.
    final used = {
      for (final d in days.values)
        for (final t in d['trips']) t[1],
    };
    templates.removeWhere((key, _) => !used.contains(key));
  }

  try {
    // The closest dates first, in case there are not requests for all.
    var left = maxDays;
    for (final date in dates) {
      final day = days[date], check = checkDue(day, date, today);
      final owed = {...?(day?['owed'] as List?)?.cast<String>()};
      if (check == Check.none && owed.isEmpty) continue;
      if (left-- <= 0) break;
      final known = <String>{
        if (check == Check.known)
          for (final t in day['trips']) t[0],
      };
      final sure = check == Check.full ? operators.keys.toSet() : {...known, ...owed};
      final audit = {
        if (check == Check.known)
          for (final r in operators.keys)
            if (!sure.contains(r) && rng.nextDouble() < auditShare) r,
      };
      // A new day is stored whole or not at all: do not start what cannot be finished.
      if (day == null && requestsLeft != null && requestsLeft() < sure.length * 1.1) throw const OutOfRequests();
      await ask(date, {...sure, ...audit}, check: check, audit: audit);
      onDay();
    }
    // What was found to have changed, on the dates already gone through.
    if (left > 0) {
      for (final date in dates) {
        final owed = {
          for (final String r in days[date]?['owed'] ?? const [])
            if (!(asked[date]?.contains(r) ?? false)) r,
        };
        if (owed.isNotEmpty) await ask(date, owed);
      }
    }
  } finally {
    finish();
  }
}

/// Status that mean Buscyl does not want more requests.
const _blocked = {401, 403, 429};

Future<T> _unlessBlocked<T>(Future<T> Function() request) async {
  try {
    return await request();
  } on BuscylException catch (e) {
    if (_blocked.contains(e.status)) throw Stop('Buscyl refuses the requests (HTTP ${e.status})');
    rethrow;
  }
}

/// The trips of some routes on a date, and the routes that failed or could not be asked for.
/// [stop] is why the run has to end, if it does.
Future<({Map<String, List<List>> found, Set<String> failed, Stop? stop})> _askRoutes(
  BuscylApi api,
  String date,
  Map<String, String> operators,
  Map<String, dynamic> templates,
  String today,
) async {
  final start = dayStart(date);
  final found = <String, List<List>>{};
  final fetching = <String, Future<void>>{};
  var consecutive = 0;
  Stop? stop;

  Future<void> fetchTemplate(String key, String operatorId, Map trip) async {
    final known = templates[key];
    if (known != null && _daysBetween(known['fetched'], today) < _templateDays) return;
    final List times;
    try {
      times = await _unlessBlocked(() => api.passingTimes(operatorId, trip['iIdExpedicion'], date));
    } on NoPassingTimes {
      // Buscyl does not have them and will not: buildData leaves the trip out.
      templates[key] = {'fetched': today, 'stops': [], 'offsets': []};
      return;
    }
    times.sort((a, b) => (a['iOrden'] as num).compareTo(b['iOrden'] as num));
    final departure = _epoch(trip['dtHora']);
    templates[key] = {
      'fetched': today,
      'stops': [for (final p in times) p['iIdParada']],
      'offsets': [for (final p in times) _epoch(p['dtHora']) - departure],
    };
  }

  Future<void> template(String key, String operatorId, Map trip) =>
      fetching[key] ??= fetchTemplate(key, operatorId, trip).onError((Object e, st) {
        fetching.remove(key); // It can be asked for again.
        Error.throwWithStackTrace(e, st);
      });

  Future<List<List>> route(String routeId) async {
    final operatorId = operators[routeId]!;
    final trips = <List>[];
    for (final t in await _unlessBlocked(() => api.trips(operatorId, routeId, date))) {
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
    return trips;
  }

  Future<Set<String>> round(Iterable<String> routeIds) async {
    final queue = Queue.of(routeIds), failed = <String>{};
    Future<void> worker() async {
      while (queue.isNotEmpty && stop == null) {
        final id = queue.removeFirst();
        try {
          found[id] = await route(id);
          consecutive = 0;
        } on Stop catch (e) {
          stop = e;
          failed.add(id);
        } catch (_) {
          failed.add(id);
          // It is down: asking for the rest would only make it worse.
          if (++consecutive >= _maxConsecutiveFailures) stop ??= Stop('Buscyl is not answering ($date)');
        }
      }
    }

    await Future.wait([for (var i = 0; i < _workers; i++) worker()]);
    return failed..addAll(queue);
  }

  var failed = await round(operators.keys);
  if (failed.isNotEmpty && stop == null) failed = await round(failed);
  return (found: found, failed: failed, stop: stop);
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
