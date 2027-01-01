import 'package:flutter/foundation.dart';

import '../catalog.dart';
import '../models.dart';
import 'gtfs_source.dart';

/// A bus on its way to a stop: when it was [planned] there and when it is [expected].
typedef Arrival = ({String line, String direction, DateTime planned, DateTime expected});

/// City buses of Salamanca: GTFS timetable, with the live times of the operator's website
/// (https://salamancadetransportes.com/tiempos-de-llegada). That query is not documented.
class SalamancaSource extends GtfsSource {
  SalamancaSource() : super(salamanca);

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
      getJson(
        _url(code),
        timeout: const Duration(seconds: 6),
      ).then(parseArrivals).catchError((_) => const <Arrival>[]), // The timetable is still useful.
    )).$2;
  }

  // Browsers cannot read the website (no CORS): on web it goes through worker/.
  static String _url(String code) => kIsWeb
      ? '$liveProxy/salamanca/arrivals?stop=$code'
      : 'https://salamancadetransportes.com/api/siri/arrivals?stop=$code';

  static List<Arrival> parseArrivals(dynamic json) => [
    for (final a in json['data'] as List)
      if ((DateTime.tryParse('${a['aimedArrival']}'), DateTime.tryParse('${a['expectedArrival']}')) case (
        final planned?,
        final expected?,
      ))
        (line: '${a['lineCode']}', direction: '${a['directionName'] ?? ''}', planned: planned, expected: expected),
  ];

  /// The website's planned times can be a couple of minutes off the timetable's. Buses of the
  /// same line are farther apart.
  static const _tolerance = Duration(minutes: 3);

  static String _place(String? s) => fold(s ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();

  /// Puts the live [arrivals] in place of the [scheduled] departures they stand for. Those
  /// without live times stay as planned: the website does not follow every bus.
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
      final direction = _place(a.direction);
      final routes = [
        for (final id in c.routesByStop[stopId] ?? const <String>{})
          if (Departure.ofRoute(c, id, a.expected, live: true) case final d when d.lineCode == a.line) d,
      ];
      bool endsHere(Departure d) => c.stopsByRoute[d.routeId]?.last == stopId;

      Duration off(Departure d) => d.time.difference(a.planned).abs();
      Departure? match;
      for (final d in pending) {
        if (d.lineCode != a.line || off(d) > _tolerance) continue;
        // Some lines come without direction.
        if (direction.isNotEmpty && _place(d.headsign) != direction) continue;
        if (match == null || off(d) < off(match)) match = d;
      }
      // Without direction, at the line's terminus it may be a bus that ends its trip.
      if (direction.isEmpty && routes.any((d) => endsHere(d) && c.routeById[d.routeId]?['is_main'] == true)) continue;
      pending.remove(match);
      final like = match ?? routes.where((d) => _place(d.headsign) == direction && !endsHere(d)).firstOrNull;
      // Not a departure, or already gone; one just due may still be at the stop.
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
}
