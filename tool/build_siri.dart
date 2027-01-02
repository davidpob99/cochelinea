// Converts the timetables of the operators that publish it through SIRI into the files the app
// downloads (see build_gtfs.dart). The service behind their apps (SOAP, not documented) has it
// all: LinesDiscovery gives the lines with their stops and shapes, and GetProductionTimetable every
// trip. It is the same timetable their live times refer to (see lib/sources/siri_source.dart).
//
// Palencia: PALBUS publishes no GTFS. ALSA's feed has it too (see alsa.dart), but with other times
// and without the reduced service of some holidays: it is only the fallback. About a month.
// Ávila, Soria and Segovia (Avanza): their GTFS in the NAP are often expired. About a week.
//
// dart run tool/build_siri.dart <city> <output folder> [GTFS zip]
//
// With the operator's GTFS, even if it is expired, the stops take their names from it: SIRI
// has them shortened or in capitals.
import 'dart:convert';
import 'dart:io';

import 'package:cochelinea/sources/siri.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'alsa.dart';
import 'build_gtfs.dart';

/// A network with SIRI. Its service is in lib/sources/siri.dart, under the same id.
class SiriCity {
  final String operator, agencyId, province;

  /// Name and color of its lines by code: SIRI has no colors, and the names often in capitals. A
  /// line that is not here keeps SIRI's name.
  final Map<String, (String name, String color)> lines;

  /// For the lines without one.
  final String color;

  /// How many days each request covers and how many requests there are, at most: until one has
  /// no trips.
  final int days, requests;

  /// How many days before today the first one starts. Avanza's service leaves out some lines if it
  /// is today. The trips of those days never come.
  final int daysBefore;

  /// Whether the destination is the one SIRI gives for the trips, and not their last stop.
  final bool ownHeadsigns;

  /// Id of the stop with a SIRI reference.
  final String Function(String ref) stopId;

  const SiriCity({
    required this.operator,
    required this.agencyId,
    required this.province,
    required this.lines,
    required this.color,
    this.days = 31,
    this.requests = 1,
    this.daysBefore = 0,
    this.ownHeadsigns = false,
    this.stopId = _sameId,
  });
}

String _sameId(String ref) => ref;

final siriCities = {
  'palencia': SiriCity(
    operator: alsaCities['palencia']!.operator,
    agencyId: '300', // ALSA's in its feed, kept for the same operator.
    province: '34',
    // The last two are not in ALSA's feed.
    lines: {
      for (final l in alsaCities['palencia']!.lines) l.code: (l.name, l.color!),
      '6': ('Plaza de León - Monte El Viejo', '673B15'),
      '7': ('Plaza de León - Cementerio', '3FC8EB'),
    },
    color: '3FC8EB',
    days: 7,
    requests: 10,
    ownHeadsigns: true,
    stopId: alsaStopId,
  ),
  // The colors of Avanza's lines are the ones in their GTFS.
  'avila': const SiriCity(
    operator: 'AvilaBus',
    agencyId: '14_1',
    province: '5',
    lines: {
      '1': ('Escuela de Policía - San Nicolás', 'ED1C24'),
      '2': ('Centro Universitario - Hospital Provincial', '00A550'),
      '3': ('Circular', '2E3092'),
      '4': ('Escuela de Policía - El Pinar', 'F58326'),
      '5': ('Circular', 'A54686'),
      '6': ('Escuela de Policía - Igualdad', 'EC008B'),
      '11': ('El Pinar - Aldea del Rey Niño', '804000'),
      '17': ('Escuela de Policía - Santuario de Sonsoles', '808040'),
      '18': ('Escuela de Policía - Cementerio', '408080'),
    },
    color: '844794',
    daysBefore: 1,
  ),
  'soria': const SiriCity(
    operator: 'Avanza Soria',
    agencyId: '3_1',
    province: '42',
    lines: {
      'L1': ('Pajaritos - Royales - San Pedro - Hospitales', '103056'),
      'L2': ('Centro - Barriada - Tejera - Santa Bárbara', 'E81A39'),
      'L3': ('Royales - Pajaritos - San Pedro - Hospitales', '019FDE'),
      'L4': ('Centro - Hospitales - Estación de Autobuses', 'EE6123'),
      'L4E': ('Centro - Polígono - Las Casas (barrio)', 'EE6123'),
      'EX': ('Exprés Polígono', 'F39600'),
      'C': ('Circular domingos y festivos', '844794'),
    },
    color: '844794',
    daysBefore: 1,
  ),
  'segovia': const SiriCity(
    operator: 'Avanza Segovia',
    agencyId: '65_001',
    province: '40',
    lines: {
      '1': ('San José - Colón', 'F08EB5'),
      '2': ('San Lorenzo - Colón', 'D1CC00'),
      '3': ('El Carmen - Colón', 'A44918'),
      '4': ('Carretera de Soria - Hospital General', 'EF7E00'),
      '5': ('Nueva Segovia - Colón', 'E31323'),
      '6': ('Puente de Hierro - Paseo del Salón', '4EAE33'),
      '7': ('Colón - Barrio Comunidad Ciudad y Tierra - Centro Comercial', '1D61AC'),
      '8': ('Polígono de Hontoria - Hontoria - Puente de Hierro - Colón', '3CBEEF'),
      '9': ('Puente de Hierro - Plaza de Artillería - Zamarramala', '046532'),
      '10': ('Plaza Mayor - San Lorenzo - Acueducto', 'B6107D'),
      '11': ('Acueducto - Estación AVE', '552671'),
      '12': ('Centro - Estación AVE', 'FFDA00'),
      'B': ('Búho', '767271'),
    },
    color: '844794',
    daysBefore: 1,
  ),
};

Future<void> main(List<String> args) async {
  tzdata.initializeTimeZones();
  final [id, out, ...rest] = args;
  final city = siriCities[id] ?? (throw ArgumentError('Unknown SIRI city: $id'));
  final service = siriServices[id]!;
  final now = tz.TZDateTime.now(tz.getLocation('Europe/Madrid'));
  final lines = await _post(service, linesRequest(service), 'LinesDiscovery');
  final refs = [for (final l in siriAll(lines, 'AnnotatedLineRef')) siriText(l, 'LineRef')!];
  if (refs.isEmpty) throw FormatException('${city.operator} returned no lines');
  final timetables = <String>[];
  for (var i = 0; i < city.requests; i++) {
    final from = DateTime.utc(now.year, now.month, now.day - city.daysBefore + city.days * i);
    final to = from.add(Duration(days: city.days - 1));
    final answers = [
      for (final line in refs)
        await _post(service, timetableRequest(service, line, from, to), 'GetProductionTimetable'),
    ];
    if (!answers.any((xml) => xml.contains('<DatedCall>'))) break;
    timetables.addAll(answers);
  }
  publish(
    buildSiri(
      id,
      lines,
      timetables,
      from: _date(now),
      stopNames: rest.isEmpty ? const {} : gtfsStopNames(readGtfs(await fetch(rest.single))),
    ),
    out,
  );
}

/// Name of each stop of a GTFS feed by its code, which is its SIRI reference.
Map<String, String> gtfsStopNames(Map<String, List<Row>> gtfs) => {
  for (final s in gtfs['stops'] ?? const <Row>[])
    if (s case {'stop_code': final code, 'stop_name': final name} when name.isNotEmpty) code: name,
};

/// The app's data from the answers of the SIRI service of [id], with the timetable from the ISO
/// date [from] on.
Output buildSiri(
  String id,
  String lines,
  List<String> timetables, {
  required String from,
  Map<String, String> stopNames = const {},
}) => buildGtfs(
  siriTables(id, lines, timetables, from: from, stopNames: stopNames),
  prefix: id,
  provinceOf: (_) => siriCities[id]!.province,
  mergeDays: true,
);

/// The trips that start before this hour belong to the service of the day before.
const _dayStart = 5;

/// The answers of a SIRI service as the tables of a GTFS feed.
Map<String, List<Row>> siriTables(
  String id,
  String lines,
  List<String> timetables, {
  required String from,
  Map<String, String> stopNames = const {},
}) {
  tzdata.initializeTimeZones();
  final city = siriCities[id]!, service = siriServices[id]!;
  final names = {
    for (final stop in siriAll(lines, 'StopPointInPattern'))
      siriText(stop, 'StopPointRef')!: stopNames[siriText(stop, 'StopPointRef')] ?? siriName(stop, 'StopName')!,
  };
  final trips = <Row>[], stopTimes = <Row>[];
  final dates = <String>{}, running = <String>{};
  for (final frame in timetables.expand((xml) => siriAll(xml, 'DatedTimetableVersionFrame'))) {
    final line = siriText(frame, 'LineRef')!, direction = siriText(frame, 'DirectionRef')!;
    for (final journey in siriAll(frame, 'DatedVehicleJourney')) {
      // Some calls do not say at which stop.
      final calls = siriAll(journey, 'DatedCall').where((c) => siriText(c, 'StopPointRef') != null).toList();
      if (calls.length < 2) continue;
      final start = DateTime.parse(siriText(calls.first, 'AimedArrivalTime')!.substring(0, 19));
      final day = start.hour < _dayStart ? DateTime(start.year, start.month, start.day - 1) : start;
      final date = _date(day), id = '${trips.length}';
      dates.add(date);
      running.add(line);
      trips.add({
        'trip_id': id,
        'route_id': line,
        'service_id': date,
        'direction_id': service.direction(line, direction)!,
        'trip_headsign': city.ownHeadsigns
            ? siriText(frame, 'DestinationDisplay') ?? ''
            : names[siriText(calls.last, 'StopPointRef')] ?? '',
        'shape_id': '$line-$direction',
      });
      for (final (i, call) in calls.indexed) {
        stopTimes.add({
          'trip_id': id,
          'stop_id': city.stopId(siriText(call, 'StopPointRef')!),
          'stop_sequence': '${i + 1}',
          'departure_time': _gtfsTime(date, DateTime.parse(siriText(call, 'AimedArrivalTime')!)),
        });
      }
    }
  }

  final routes = <Row>[], shapes = <Row>[];
  final stops = <String, Row>{};
  for (final l in siriAll(lines, 'AnnotatedLineRef')) {
    final line = siriText(l, 'LineRef')!;
    // The special ones only run on some dates.
    if (running.contains(line)) {
      final (name, color) = city.lines[line] ?? (siriName(l, 'LineName')!, city.color);
      routes.add({
        'route_id': line,
        'agency_id': city.agencyId,
        'route_short_name': line,
        'route_long_name': name,
        'route_color': color,
        'route_text_color': _textOn(color),
      });
    }
    for (final direction in siriAll(l, 'Direction')) {
      final shape = '$line-${siriText(direction, 'DirectionRef')}';
      var points = 0;
      for (final stop in siriAll(direction, 'StopPointInPattern')) {
        final ref = siriText(stop, 'StopPointRef')!;
        stops[ref] = {
          'stop_id': city.stopId(ref),
          'stop_code': ref,
          'stop_name': names[ref]!,
          'stop_lat': siriText(stop, 'Latitude')!,
          'stop_lon': siriText(stop, 'Longitude')!,
        };
        for (final p in siriAll(stop, 'Point')) {
          shapes.add({
            'shape_id': shape,
            'shape_pt_sequence': '${points++}',
            'shape_pt_lat': siriText(p, 'Latitude')!,
            'shape_pt_lon': siriText(p, 'Longitude')!,
          });
        }
      }
    }
  }
  final ids = {for (final s in stops.values) s['stop_id']};
  if (ids.length < stops.length) throw const FormatException('Two stops have the same id: see SiriCity.stopId');
  final unknown = {for (final s in stopTimes) s['stop_id']}.difference(ids);
  if (unknown.isNotEmpty) throw FormatException('${city.operator} has trips to unknown stops: $unknown');
  if (dates.isEmpty) throw FormatException('${city.operator} has no trips');

  String compact(String date) => date.replaceAll('-', '');
  return {
    'agency': [
      {'agency_id': city.agencyId, 'agency_name': city.operator, 'agency_timezone': 'Europe/Madrid'},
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

/// Black or white, whichever reads better on the [color].
String _textOn(String color) {
  final rgb = int.parse(color, radix: 16);
  final light = 0.299 * (rgb >> 16) + 0.587 * (rgb >> 8 & 255) + 0.114 * (rgb & 255);
  return light > 160 ? '000000' : 'FFFFFF';
}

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

String linesRequest(SiriService service) =>
    service.request('LinesDiscovery', '${service.credentials}<s:LinesDetailLevel>full</s:LinesDetailLevel>');

/// The trips of a line between two days, both included.
String timetableRequest(SiriService service, String line, DateTime from, DateTime to) => service.request(
  'GetProductionTimetable',
  '<s:ValidityPeriod><s:StartTime>${_date(from)}T00:00:00</s:StartTime>'
      '<s:EndTime>${_date(to)}T23:59:59</s:EndTime></s:ValidityPeriod>'
      '<s:Lines><s:LineDirection><s:LineRef>$line</s:LineRef></s:LineDirection></s:Lines>',
);

/// The answer to a request, trying again twice if it fails.
Future<String> _post(SiriService service, String body, String operation) async {
  for (var attempt = 1; ; attempt++) {
    try {
      final xml = await _postOnce(service, body, operation);
      // A refusal of the WAF is a web page with status 200.
      if (!xml.contains('${operation}Response')) throw Exception('Not a SIRI answer');
      return xml;
    } catch (e) {
      if (attempt == 3) rethrow;
      stderr.writeln('$operation: $e; trying again');
      await Future.delayed(Duration(seconds: 5 * attempt));
    }
  }
}

Future<String> _postOnce(SiriService service, String body, String operation) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 30);
  try {
    final req = await client.postUrl(Uri.parse(service.url));
    service.headers(operation).forEach(req.headers.set);
    req.add(utf8.encode(body));
    final res = await req.close().timeout(const Duration(seconds: 60));
    final text = await res.transform(utf8.decoder).join().timeout(const Duration(minutes: 1));
    if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode} from ${service.url}');
    return text;
  } finally {
    client.close(force: true);
  }
}
