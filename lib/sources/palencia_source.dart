import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../catalog.dart';
import '../models.dart';
import 'gtfs_source.dart';

/// A bus on its way to a stop: when it was [planned] there and when it is [expected].
typedef Arrival = ({String line, String destination, String vehicle, DateTime planned, DateTime expected});

/// City buses of Palencia: GTFS timetable, with the live times of the operator's app (PALBUS).
/// They come by SIRI (GetStopMonitoring, SOAP) from https://www.palbus.es/Siri/SiriWS.asmx, which
/// is not documented. Each stop is asked for by its SIRI reference, kept as the stop's `code` by
/// tool/build_gtfs.dart with tool/palbus_siri.dart.
class PalenciaSource extends GtfsSource {
  PalenciaSource() : super(palencia);

  final _live = <String, (DateTime, Future<List<Arrival>>)>{};

  @override
  Future<List<Departure>> departures(String stopId) async {
    final c = await catalog();
    final arrivals = await _arrivals(c.stopById[stopId]?['code']);
    final now = DateTime.now();
    // Late buses are still to come although their planned time has passed.
    final scheduled = c.schedule.departures(c, stopId, now, const {}, late: maxLate);
    return mergeArrivals(c, stopId, scheduled, arrivals, now);
  }

  /// How long after its planned time a bus is still looked for.
  static const maxLate = Duration(hours: 1);

  Future<List<Arrival>> _arrivals(String? code) {
    if (code == null) return Future.value(const []);
    final now = DateTime.now();
    _live.removeWhere((_, e) => !now.isBefore(e.$1));
    // A bit less than the favorites refresh (30 s), so each refresh gets new data.
    return (_live[code] ??= (
      now.add(const Duration(seconds: 25)),
      _fetch(code)
          .then((xml) => parseArrivals(xml))
          .catchError((_) => const <Arrival>[]), // The timetable is still useful.
    )).$2;
  }

  // The WAF of palbus.es only lets the app's user agent through. The native app talks to it
  // directly, like the real PALBUS app; a browser cannot (no CORS, and it cannot set that header),
  // so on web the SOAP call is made for it by worker/.
  static const _userAgent = 'ksoap2-android/2.6.0+';
  static const _siriUrl = 'https://www.palbus.es/Siri/SiriWS.asmx';

  Future<String> _fetch(String code) async {
    const timeout = Duration(seconds: 6);
    final http.Response res;
    if (kIsWeb) {
      res = await http.get(Uri.parse('$liveProxy/palencia/monitoring?stop=$code')).timeout(timeout);
    } else {
      res = await http
          .post(
            Uri.parse(_siriUrl),
            headers: const {
              'User-Agent': _userAgent,
              'Content-Type': 'text/xml; charset=utf-8',
              'SOAPAction': '"http://tempuri.org/GetStopMonitoring"',
            },
            body: monitoringRequest(code),
          )
          .timeout(const Duration(seconds: 8));
    }
    if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode} from PALBUS');
    return res.body;
  }

  /// The SOAP request that asks PALBUS for the live buses of one stop. worker/ builds the same one.
  /// The `Request` and `ServiceRequestInfo` wrappers are unqualified (xmlns=""): left in the
  /// tempuri namespace, the service answers "Empty request".
  static String monitoringRequest(String code) =>
      '<?xml version="1.0" encoding="UTF-8"?>'
      '<soap:Envelope xmlns:soap="http://schemas.xmlsoap.org/soap/envelope/"><soap:Body>'
      '<GetStopMonitoring xmlns="http://tempuri.org/"><request>'
      '<ServiceRequestInfo xmlns="" xmlns:s="http://www.siri.org.uk/siri">'
      '<s:RequestTimestamp>${DateTime.now().toUtc().toIso8601String()}</s:RequestTimestamp>'
      '<s:AccountId>siripalbus</s:AccountId><s:AccountKey>siri1palbus*</s:AccountKey>'
      '<s:RequestorRef>cochelinea</s:RequestorRef></ServiceRequestInfo>'
      '<Request xmlns="" xmlns:s="http://www.siri.org.uk/siri" version="2.0">'
      '<s:RequestTimestamp>${DateTime.now().toUtc().toIso8601String()}</s:RequestTimestamp>'
      '<s:MonitoringRef>$code</s:MonitoringRef></Request>'
      '</request></GetStopMonitoring></soap:Body></soap:Envelope>';

  static final _visit = RegExp(r'<MonitoredStopVisit\b[^>]*>(.*?)</MonitoredStopVisit>', dotAll: true);

  static String? _tag(String xml, String tag) =>
      RegExp('<$tag\\b[^>]*>(.*?)</$tag>', dotAll: true).firstMatch(xml)?[1]?.trim();

  /// Live buses in the SIRI answer for one stop. A time without a zone is already local (the
  /// planned ones); the expected ones carry an offset, so they are brought to local time.
  static List<Arrival> parseArrivals(String xml) {
    final out = <Arrival>[];
    for (final m in _visit.allMatches(xml)) {
      final visit = m[1]!;
      final line = _tag(visit, 'LineRef') ?? _tag(visit, 'PublishedLineName');
      final aimed = DateTime.tryParse(_tag(visit, 'AimedArrivalTime') ?? '');
      final expectedText = _tag(visit, 'ExpectedArrivalTime') ?? _tag(visit, 'AimedArrivalTime');
      final expected = DateTime.tryParse(expectedText ?? '');
      if (line == null || aimed == null || expected == null) continue;
      out.add((
        line: line,
        destination: _tag(visit, 'DestinationName') ?? _tag(visit, 'DestinationShortName') ?? '',
        vehicle: _tag(visit, 'VehicleRef') ?? '',
        planned: aimed.toLocal(),
        expected: expected.toLocal(),
      ));
    }
    return out..sort((a, b) => a.expected.compareTo(b.expected));
  }

  /// How far a live bus can be from a planned one to be taken for it. SIRI's planned time and the
  /// timetable's can differ by a couple of minutes; buses of the same line are farther apart.
  static const _tolerance = Duration(minutes: 10);

  static String _place(String? s) => fold(s ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();

  /// Puts the live [arrivals] in place of the [scheduled] departures they stand for, matched by
  /// line and planned time. A stop is served by each line in one direction, so the line alone
  /// tells them apart; the destination only helps choose the route of a live-only bus. Departures
  /// without a live bus stay as planned: SIRI does not follow every bus.
  static List<Departure> mergeArrivals(
    Catalog c,
    String stopId,
    List<Departure> scheduled,
    List<Arrival> arrivals,
    DateTime now,
  ) {
    final pending = [...scheduled];
    final out = <Departure>[];
    for (final a in arrivals) {
      Duration off(Departure d) => d.time.difference(a.planned).abs();
      Departure? match;
      for (final d in pending) {
        if (d.lineCode != a.line || off(d) > _tolerance) continue;
        if (match == null || off(d) < off(match)) match = d;
      }
      if (match != null) pending.remove(match);
      final like = match ?? _routeFor(c, stopId, a);
      // Not a departure (the line ends here, or is unknown), or already gone; one just due may
      // still be at the stop.
      if (like == null || a.expected.isBefore(now.subtract(const Duration(minutes: 1)))) continue;
      out.add(
        Departure(
          routeId: like.routeId,
          lineId: like.lineId,
          lineCode: like.lineCode,
          headsign: like.headsign,
          time: a.expected,
          live: true,
        ),
      );
    }
    return [...out, ...pending.where((d) => !d.time.isBefore(now))]..sort((a, b) => a.time.compareTo(b.time));
  }

  /// A departure of the line's route at the stop, for a live bus with no planned one. Among the
  /// routes of that line that go on after the stop, the one whose destination matches, else any.
  static Departure? _routeFor(Catalog c, String stopId, Arrival a) {
    Departure? best;
    for (final routeId in c.routesByStop[stopId] ?? const <String>{}) {
      if (c.stopsByRoute[routeId]?.last == stopId) continue; // Buses ending here are also reported.
      final d = Departure.ofRoute(c, routeId, a.expected, live: true);
      if (d.lineCode != a.line) continue;
      if (best == null || _place(d.headsign) == _place(a.destination)) best = d;
    }
    return best;
  }
}
