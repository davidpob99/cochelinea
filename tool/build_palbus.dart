// Converts the timetable of Palencia's city buses into the files the app downloads (see
// build_gtfs.dart). PALBUS publishes no GTFS, but the service behind its app (SIRI, SOAP, not
// documented) has it all: LinesDiscovery gives the lines with their stops and shapes, and
// GetProductionTimetable every trip, for about a month. It is the same timetable its live times
// refer to (see lib/sources/palencia_source.dart). ALSA's feed has it too (see alsa.dart), but
// with other times and without the reduced service of some holidays: it is only the fallback.
//
// dart run tool/build_palbus.dart <output folder>
import 'dart:convert';
import 'dart:io';

import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'alsa.dart';
import 'build_gtfs.dart';

const _siriUrl = 'https://www.palbus.es/Siri/SiriWS.asmx';

// palbus.es is behind a WAF (Imperva/Incapsula) that only lets the app's user agent through.
const _userAgent = 'ksoap2-android/2.6.0+';

/// The timetable is asked for week by week, until one has no trips or for this many.
const _maxWeeks = 10;

Future<void> main(List<String> args) async {
  tzdata.initializeTimeZones();
  final now = tz.TZDateTime.now(tz.getLocation('Europe/Madrid'));
  final lines = await _post(linesRequest(), 'LinesDiscovery');
  final refs = [for (final l in _all(lines, 'AnnotatedLineRef')) _tag(l, 'LineRef')!];
  if (refs.isEmpty) throw const FormatException('PALBUS returned no lines');
  final timetables = <String>[];
  for (var week = 0; week < _maxWeeks; week++) {
    final from = DateTime.utc(now.year, now.month, now.day + 7 * week), to = from.add(const Duration(days: 6));
    final answers = [for (final line in refs) await _post(timetableRequest(line, from, to), 'GetProductionTimetable')];
    if (!answers.any((xml) => xml.contains('<DatedCall>'))) break;
    timetables.addAll(answers);
  }
  publish(buildPalbus(lines, timetables, from: _date(now)), args.single);
}

/// The app's data from PALBUS' answers, with the timetable from the ISO date [from] on.
Output buildPalbus(String lines, List<String> timetables, {required String from}) => buildGtfs(
  palbusTables(lines, timetables, from: from),
  prefix: 'palencia',
  provinceOf: (_) => '34',
  mergeDays: true,
);

/// PALBUS' answers as the tables of a GTFS feed.
Map<String, List<Row>> palbusTables(String lines, List<String> timetables, {required String from}) {
  tzdata.initializeTimeZones();
  final trips = <Row>[], stopTimes = <Row>[];
  final dates = <String>{}, running = <String>{};
  for (final frame in timetables.expand((xml) => _all(xml, 'DatedTimetableVersionFrame'))) {
    final line = _tag(frame, 'LineRef')!, direction = _tag(frame, 'DirectionRef')!;
    for (final journey in _all(frame, 'DatedVehicleJourney')) {
      final calls = _all(journey, 'DatedCall').toList();
      if (calls.length < 2) continue;
      final date = _tag(calls.first, 'AimedArrivalTime')!.substring(0, 10), id = '${trips.length}';
      dates.add(date);
      running.add(line);
      trips.add({
        'trip_id': id,
        'route_id': line,
        'service_id': date,
        // The variants of a line are 1 and 2, 11 and 12, 21 and 22: outward and return.
        'direction_id': int.parse(direction).isOdd ? '0' : '1',
        'trip_headsign': _tag(frame, 'DestinationDisplay') ?? '',
        'shape_id': '$line-$direction',
      });
      for (final (i, call) in calls.indexed) {
        stopTimes.add({
          'trip_id': id,
          'stop_id': alsaStopId(_tag(call, 'StopPointRef')!),
          'stop_sequence': '${i + 1}',
          'departure_time': _gtfsTime(date, DateTime.parse(_tag(call, 'AimedArrivalTime')!)),
        });
      }
    }
  }

  final known = {
    for (final l in [...alsaCities['palencia']!.lines, ..._otherLines]) l.code: l,
  };
  final routes = <Row>[], shapes = <Row>[];
  final stops = <String, Row>{};
  for (final l in _all(lines, 'AnnotatedLineRef')) {
    final line = _tag(l, 'LineRef')!;
    // The special ones only run on some dates.
    if (running.contains(line)) {
      routes.add({
        'route_id': line,
        'agency_id': _agency,
        'route_short_name': line,
        'route_long_name': known[line]?.name ?? _tag(l, 'LineName')!,
        'route_color': known[line]?.color ?? '3FC8EB',
        'route_text_color': 'FFFFFF',
      });
    }
    for (final direction in _all(l, 'Direction')) {
      final shape = '$line-${_tag(direction, 'DirectionRef')}';
      var points = 0;
      for (final stop in _all(direction, 'StopPointInPattern')) {
        final ref = _tag(stop, 'StopPointRef')!;
        stops[ref] = {
          'stop_id': alsaStopId(ref),
          'stop_code': ref,
          'stop_name': _tag(stop, 'StopName')!,
          'stop_lat': _tag(stop, 'Latitude')!,
          'stop_lon': _tag(stop, 'Longitude')!,
        };
        for (final p in _all(stop, 'Point')) {
          shapes.add({
            'shape_id': shape,
            'shape_pt_sequence': '${points++}',
            'shape_pt_lat': _tag(p, 'Latitude')!,
            'shape_pt_lon': _tag(p, 'Longitude')!,
          });
        }
      }
    }
  }
  final ids = {for (final s in stops.values) s['stop_id']};
  if (ids.length < stops.length) throw const FormatException('Two PALBUS stops have the same id: see alsaStopId');
  final unknown = {for (final s in stopTimes) s['stop_id']}.difference(ids);
  if (unknown.isNotEmpty) throw FormatException('PALBUS has trips to unknown stops: $unknown');
  if (dates.isEmpty) throw const FormatException('PALBUS has no trips');

  String compact(String date) => date.replaceAll('-', '');
  return {
    'agency': [
      {'agency_id': _agency, 'agency_name': alsaCities['palencia']!.operator, 'agency_timezone': 'Europe/Madrid'},
    ],
    'routes': routes,
    'trips': trips,
    'stop_times': stopTimes,
    'stops': [...stops.values],
    'shapes': shapes,
    // Only to tell the days without service from those without a timetable yet.
    'calendar': [
      {
        'service_id': 'none',
        for (final day in ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday']) day: '0',
        'start_date': compact(from),
        'end_date': compact(dates.reduce((a, b) => a.compareTo(b) > 0 ? a : b)),
      },
    ],
    'calendar_dates': [
      for (final date in dates) {'service_id': date, 'date': compact(date), 'exception_type': '1'},
    ],
  };
}

/// ALSA's id in its feed, kept for the same operator.
const _agency = '300';

/// The lines ALSA's feed does not have. PALBUS writes their names in capitals.
const _otherLines = [
  AlsaLine('6', 'Plaza de León - Monte El Viejo', [], color: '673B15'),
  AlsaLine('7', 'Plaza de León - Cementerio', []),
];

/// PALBUS' number of the stops that have another one in ALSA's ids.
const _palbusOfAlsa = {
  '128': '159',
  '156': '161',
  '157': '162',
  '158': '156',
  '159': '158',
  '160': '157',
  '161': '160',
  '162': '163',
};
final _alsaOfPalbus = {for (final MapEntry(:key, :value) in _palbusOfAlsa.entries) value: key};

/// The id in ALSA's feed of the PALBUS stop [ref]. The timetable came only from there at first:
/// with the same ids, the favorite stops are kept, and that feed can still replace this one.
String alsaStopId(String ref) => '00062${(_alsaOfPalbus[ref] ?? ref).padLeft(3, '0')}00000001';

/// The PALBUS number of a stop of ALSA's feed, null if it has none.
String? palbusRef(String alsaId) {
  final number = RegExp(r'^000620*(\d+)0{7}1$').firstMatch(alsaId)?[1];
  if (number == null || number == '23') return null; // Don Sancho: only ALSA has it.
  return _palbusOfAlsa[number] ?? number;
}

/// "HH:MM:SS" from noon minus 12 h of the service [date], over 24 h after midnight.
String _gtfsTime(String date, DateTime time) {
  final [y, m, d] = date.split('-').map(int.parse).toList();
  final noon = tz.TZDateTime(tz.getLocation('Europe/Madrid'), y, m, d, 12);
  final s = time.difference(noon).inSeconds + 12 * 3600;
  String two(int n) => '$n'.padLeft(2, '0');
  return '${two(s ~/ 3600)}:${two(s ~/ 60 % 60)}:${two(s % 60)}';
}

// --- SIRI --------------------------------------------------------------------

String _date(DateTime d) => d.toIso8601String().substring(0, 10);

const _credentials =
    '<s:AccountId>siripalbus</s:AccountId><s:AccountKey>siri1palbus*</s:AccountKey>'
    '<s:RequestorRef>cochelinea</s:RequestorRef>';

// These wrappers must be unqualified (xmlns=""), or the service answers "Empty request".
String _request(String operation, String serviceInfo, String request) =>
    '<?xml version="1.0" encoding="UTF-8"?>'
    '<soap:Envelope xmlns:soap="http://schemas.xmlsoap.org/soap/envelope/"><soap:Body>'
    '<$operation xmlns="http://tempuri.org/"><request>$serviceInfo'
    '<Request xmlns="" xmlns:s="http://www.siri.org.uk/siri" version="2.0">'
    '<s:RequestTimestamp>${DateTime.now().toUtc().toIso8601String()}</s:RequestTimestamp>'
    '$request</Request></request></$operation></soap:Body></soap:Envelope>';

String linesRequest() => _request('LinesDiscovery', '', '$_credentials<s:LinesDetailLevel>full</s:LinesDetailLevel>');

/// The trips of a line between two days, both included.
String timetableRequest(String line, DateTime from, DateTime to) => _request(
  'GetProductionTimetable',
  '<ServiceRequestInfo xmlns="" xmlns:s="http://www.siri.org.uk/siri">'
      '<s:RequestTimestamp>${DateTime.now().toUtc().toIso8601String()}</s:RequestTimestamp>'
      '$_credentials</ServiceRequestInfo>',
  '<s:ValidityPeriod><s:StartTime>${_date(from)}T00:00:00</s:StartTime>'
      '<s:EndTime>${_date(to)}T23:59:59</s:EndTime></s:ValidityPeriod>'
      '<s:Lines><s:LineDirection><s:LineRef>$line</s:LineRef></s:LineDirection></s:Lines>',
);

/// The answer to a request, trying again twice if it fails.
Future<String> _post(String body, String operation) async {
  for (var attempt = 1; ; attempt++) {
    try {
      final xml = await _postOnce(body, operation);
      // A refusal of the WAF is a web page with status 200.
      if (!xml.contains('${operation}Response')) throw Exception('Not a SIRI answer from PALBUS');
      return xml;
    } catch (e) {
      if (attempt == 3) rethrow;
      stderr.writeln('PALBUS $operation: $e; trying again');
      await Future.delayed(Duration(seconds: 5 * attempt));
    }
  }
}

Future<String> _postOnce(String body, String operation) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 30);
  try {
    final req = await client.postUrl(Uri.parse(_siriUrl));
    req.headers.set(HttpHeaders.userAgentHeader, _userAgent);
    req.headers.set(HttpHeaders.contentTypeHeader, 'text/xml; charset=utf-8');
    req.headers.set('SOAPAction', '"http://tempuri.org/$operation"');
    req.add(utf8.encode(body));
    final res = await req.close().timeout(const Duration(seconds: 60));
    final text = await res.transform(utf8.decoder).join().timeout(const Duration(minutes: 1));
    if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode} from PALBUS');
    return text;
  } finally {
    client.close(force: true);
  }
}

/// Content of each [tag] element, which cannot have another one inside.
Iterable<String> _all(String xml, String tag) =>
    RegExp('<$tag(?: [^>]*)?>(.*?)</$tag>', dotAll: true).allMatches(xml).map((m) => m[1]!);

String? _tag(String xml, String tag) {
  final text = _all(xml, tag).firstOrNull?.trim();
  return text
      ?.replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&amp;', '&');
}
