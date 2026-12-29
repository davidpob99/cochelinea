import 'package:flutter/foundation.dart';

import '../catalog.dart';
import '../models.dart';
import 'gtfs_source.dart';

/// A bus on its way to a stop.
typedef Estimate = ({String line, String destination, String vehicle, DateTime time});

/// City buses of Burgos: GTFS timetable, with the live times of the council's website
/// (https://movilidad.aytoburgos.es/rutas-en-directo). That query is not documented.
class BurgosSource extends GtfsSource {
  BurgosSource() : super(burgos);

  final _live = <String, (DateTime, Future<List<Estimate>>)>{};

  @override
  Future<List<Departure>> departures(String stopId) async {
    final c = await catalog();
    final estimates = await _estimates(c.stopById[stopId]?['code']);
    final now = DateTime.now();
    final scheduled = c.schedule.departures(c, stopId, now, const {});
    // Late buses are still to come although their planned time has passed.
    final late = c.schedule
        .departures(c, stopId, now.subtract(maxDeviation), const {})
        .where((d) => d.time.isBefore(now));
    return mergeEstimates(c, stopId, [...late, ...scheduled], estimates, now);
  }

  Future<List<Estimate>> _estimates(String? code) {
    if (code == null) return Future.value(const []);
    final now = DateTime.now();
    _live.removeWhere((_, e) => !now.isBefore(e.$1));
    // A bit less than the favorites refresh (30 s), so each refresh gets new data.
    return (_live[code] ??= (
      now.add(const Duration(seconds: 25)),
      getJson(_url(code), timeout: const Duration(seconds: 6))
          .then((json) => parseEstimates(json, DateTime.now()))
          .catchError((_) => const <Estimate>[]), // The timetable is still useful.
    )).$2;
  }

  // Browsers cannot read the website (no CORS): on web it goes through worker/.
  static String _url(String code) {
    if (kIsWeb) return '$liveProxy/burgos/estimations?stop=$code';
    const portlet = 'as_asac_isaenext_IsaenextWebPortlet';
    return Uri.https('movilidad.aytoburgos.es', '/rutas-en-directo', {
      'p_p_id': portlet,
      'p_p_lifecycle': '2',
      'p_p_resource_id': 'resourceEstimations',
      'p_p_cacheability': 'cacheLevelPage',
      '_${portlet}_tipo': '1',
      '_${portlet}_nodoIds': '$code,',
    }).toString();
  }

  /// Farthest a bus can be from its planned time to be taken for it.
  static const maxDeviation = Duration(minutes: 15);

  /// Buses in the website's answer for one stop. It repeats some of them.
  static List<Estimate> parseEstimates(dynamic json, DateTime now) {
    final out = <(String, String, String), Estimate>{};
    for (final node in json as List) {
      for (final group in node['routeEstimationByNode'] as List) {
        for (final bus in group['publicEstimationVHExts'] as List) {
          final seconds = int.tryParse('${bus['seconds']}');
          if (seconds == null) continue;
          final line = '${group['line']}', destination = '${group['destination']}', vehicle = '${bus['vehicle']}';
          out.putIfAbsent((
            line,
            destination,
            vehicle,
          ), () => (line: line, destination: destination, vehicle: vehicle, time: now.add(Duration(seconds: seconds))));
        }
      }
    }
    return out.values.toList()..sort((a, b) => a.time.compareTo(b.time));
  }

  static String _key(String? line, String? destination) =>
      '$line|${fold(destination ?? '').replaceAll(RegExp(r'\s+'), ' ').trim()}';

  /// Puts the [estimates] in place of the [scheduled] departures they stand for. They carry
  /// no trip id, so they are paired by line, destination and time.
  static List<Departure> mergeEstimates(
    Catalog c,
    String stopId,
    List<Departure> scheduled,
    List<Estimate> estimates,
    DateTime now,
  ) {
    final pending = <String, List<Departure>>{};
    for (final d in scheduled) {
      pending.putIfAbsent(_key(d.lineCode, d.headsign), () => []).add(d);
    }
    final known = {for (final e in pending.entries) e.key: e.value.first};
    final out = <Departure>[];
    final lastLive = <String, DateTime>{};

    for (final e in estimates) {
      final key = _key(e.line, e.destination);
      final planned = pending[key] ?? const <Departure>[];
      Duration off(Departure d) => d.time.difference(e.time).abs();
      Departure? match;
      for (final d in planned) {
        if (off(d) <= maxDeviation && (match == null || off(d) < off(match))) match = d;
      }
      if (match != null) planned.remove(match);
      final like = match ?? known[key] ?? _routeTo(c, stopId, key, e.time);
      if (like == null) continue; // Not a departure: buses ending here are also estimated.
      out.add(
        Departure(
          routeId: like.routeId,
          lineId: like.lineId,
          lineCode: like.lineCode,
          headsign: like.headsign,
          time: e.time,
          live: true,
        ),
      );
      final last = lastLive[key];
      if (last == null || e.time.isAfter(last)) lastLive[key] = e.time;
    }

    pending.forEach((key, departures) {
      final last = lastLive[key];
      // The live buses are the next ones: nothing else comes before the last of them.
      out.addAll(departures.where((d) => !d.time.isBefore(now) && (last == null || d.time.isAfter(last))));
    });
    return out..sort((a, b) => a.time.compareTo(b.time));
  }

  /// A departure of the route with that line and destination, if it goes on after the stop.
  static Departure? _routeTo(Catalog c, String stopId, String key, DateTime time) {
    for (final routeId in c.routesByStop[stopId] ?? const <String>{}) {
      final d = Departure.ofRoute(c, routeId, time);
      if (_key(d.lineCode, d.headsign) == key && c.stopsByRoute[routeId]?.last != stopId) return d;
    }
    return null;
  }
}
