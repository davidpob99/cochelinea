import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../catalog.dart';
import '../models.dart';
import 'gtfs_source.dart';
import 'siri.dart';

/// A bus on its way to a stop: when it was [planned] there and when it is [expected]. It goes in
/// the [direction] of the GTFS timetable until the stop with the code [lastStop]. The stop is the
/// one number [visit] of its trip, from 0; null if the service does not tell it.
typedef Arrival = ({
  String line,
  String direction,
  String lastStop,
  int? visit,
  String vehicle,
  DateTime planned,
  DateTime expected,
});

/// City buses whose operator has a SIRI service: its timetable (see tool/build_siri.dart) with its
/// live times (GetStopMonitoring). Each stop is asked for by its SIRI reference, its `code`.
class SiriSource extends GtfsSource {
  SiriSource(super.feed) : _service = siriServices[feed.id]!;

  final SiriService _service;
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
          .then((xml) => parseArrivals(xml, _service))
          .catchError((_) => const <Arrival>[]), // The timetable is still useful.
    )).$2;
  }

  /// The native app asks the operator directly; a browser cannot (no CORS), so on web worker/ makes
  /// the SOAP request for it.
  Future<String> _fetch(String code) async {
    const operation = 'GetStopMonitoring';
    final res = kIsWeb
        ? await http.get(Uri.parse('$liveProxy/$id/monitoring?stop=$code')).timeout(const Duration(seconds: 6))
        : await http
              .post(
                Uri.parse(_service.url),
                headers: _service.headers(operation),
                body: _service.request(operation, '<s:MonitoringRef>$code</s:MonitoringRef>'),
              )
              .timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode} from $name');
    return res.body;
  }

  /// Live buses in the SIRI answer for one stop. A time without a zone is already local (the
  /// planned ones); the expected ones carry an offset, so they are brought to local time.
  static List<Arrival> parseArrivals(String xml, SiriService service) {
    final out = <Arrival>[];
    for (final visit in siriAll(xml, 'MonitoredStopVisit')) {
      final line = siriText(visit, 'LineRef');
      final number = int.tryParse(siriText(visit, 'VisitNumber') ?? '');
      final aimed = DateTime.tryParse(siriText(visit, 'AimedArrivalTime') ?? '');
      // A bus can be at its first stop long before it leaves.
      final expected = DateTime.tryParse(
        (number == 0 ? siriText(visit, 'ExpectedDepartureTime') : null) ??
            siriText(visit, 'ExpectedArrivalTime') ??
            siriText(visit, 'AimedArrivalTime') ??
            '',
      );
      if (line == null || aimed == null || expected == null) continue;
      // The buses without an estimate yet are expected in the year 1.
      if (expected.year < 2000) continue;
      final direction = service.direction(line, siriText(visit, 'DirectionRef') ?? '');
      if (direction == null) continue;
      out.add((
        line: line,
        direction: direction,
        lastStop: siriText(visit, 'DestinationRef') ?? '',
        visit: number,
        vehicle: siriText(visit, 'VehicleRef') ?? '',
        planned: aimed.toLocal(),
        expected: expected.toLocal(),
      ));
    }
    return out..sort((a, b) => a.expected.compareTo(b.expected));
  }

  /// How far a live bus can be from a planned one to be taken for it. Their planned times are the
  /// same, except by a few minutes when the timetable comes from ALSA's feed; buses of
  /// the same line are farther apart.
  static const _tolerance = Duration(minutes: 10);

  /// Whether the bus goes in the direction of a route: their ids end in it.
  static bool _follows(Arrival a, String? routeId) => routeId?.endsWith('-${a.direction}') ?? false;

  /// Puts the live [arrivals] in place of the [scheduled] departures they stand for, matched by
  /// line, direction and planned time. Departures without a live bus stay as planned: SIRI does
  /// not follow every bus.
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
      // Buses ending here are also reported. They leave again later, as another trip. Those of a
      // circular line end at their first stop, where they can be leaving instead.
      if (a.lastStop == c.stopById[stopId]?['code'] && a.visit != 0) continue;
      Duration off(Departure d) => d.time.difference(a.planned).abs();
      Departure? match;
      for (final d in pending) {
        if (d.lineCode != a.line || !_follows(a, d.routeId) || off(d) > _tolerance) continue;
        if (match == null || off(d) < off(match)) match = d;
      }
      if (match != null) pending.remove(match);
      final like = match ?? _routeFor(c, stopId, a);
      // Of an unknown line, or already gone; one just due may still be at the stop.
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

  /// A departure of the line's route at the stop, for a live bus with no planned one. Null if
  /// the line is unknown.
  static Departure? _routeFor(Catalog c, String stopId, Arrival a) {
    for (final routeId in c.routesByStop[stopId] ?? const <String>{}) {
      if (!_follows(a, routeId)) continue;
      // The service does not know where some buses end: this can be their last stop.
      if (a.lastStop.isEmpty && a.visit != 0 && c.stopsByRoute[routeId]?.last == stopId) continue;
      final d = Departure.ofRoute(c, routeId, a.expected, live: true);
      if (d.lineCode == a.line) return d;
    }
    return null;
  }
}
