import 'dart:convert';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../catalog.dart';
import '../models.dart';
import 'gtfs_realtime.dart';
import 'gtfs_schedule.dart';
import 'source.dart';

/// Where an operator's data comes from.
class GtfsFeed {
  /// Prefix of its ids.
  final String id;
  final String name;
  final TransportMode mode;

  /// Color of its stops on the map.
  final Color color;

  /// Folder with the files made by tool/build_gtfs.dart.
  final String staticBase;

  /// GTFS Realtime feeds, if any.
  final List<String> tripUpdates;
  final String? alerts;

  /// The [tripUpdates] whose times are wrong: only their delays are used.
  final Set<String> wrongTimes;

  const GtfsFeed({
    required this.id,
    required this.name,
    required this.mode,
    required this.color,
    required this.staticBase,
    this.tripUpdates = const [],
    this.alerts,
    this.wrongTimes = const {},
  });
}

const dataBase = String.fromEnvironment(
  'GTFS_BASE',
  defaultValue: 'https://raw.githubusercontent.com/davidpob99/cochelinea/data',
);

// AUVASA's feeds are plain HTTP, and neither they nor Renfe's have CORS. Browsers cannot read
// them, so on web they go through the proxy in worker/. If it fails, web shows the timetable.
const liveProxy = String.fromEnvironment('LIVE_PROXY', defaultValue: 'https://cochelinea.davidpblcrd.workers.dev');
const _auvasaLive = kIsWeb ? '$liveProxy/auvasa' : 'http://212.170.201.204:50080/GTFSRTapi/api';

/// City buses of Valladolid.
const auvasa = GtfsFeed(
  id: 'auvasa',
  name: 'AUVASA',
  mode: TransportMode.bus,
  color: Color(0xFF5AD2B8), // Light green of its brand; the dark one looks black on the map.
  staticBase: '$dataBase/auvasa',
  tripUpdates: ['$_auvasaLive/tripupdate'],
  alerts: '$_auvasaLive/alert',
);

/// City buses of Burgos. Its live times are not GTFS Realtime: see BurgosSource.
const burgos = GtfsFeed(
  id: 'burgos',
  name: 'SMYT',
  mode: TransportMode.bus,
  color: Color(0xFFD32F2F),
  staticBase: '$dataBase/burgos',
);

/// City buses of Aranda de Duero. Only the timetable: there are no live times.
const aranda = GtfsFeed(
  id: 'aranda',
  name: 'Bus Urbano Aranda',
  mode: TransportMode.bus,
  color: Color(0xFF0083C1),
  staticBase: '$dataBase/aranda',
);

/// City buses of Salamanca. Its live times are not GTFS Realtime: see SalamancaSource.
const salamanca = GtfsFeed(
  id: 'salamanca',
  name: 'Salamanca de Transportes',
  mode: TransportMode.bus,
  color: Color(0xFF2EA2E5), // Light blue of its brand.
  staticBase: '$dataBase/salamanca',
);

/// City buses of León. Only the timetable: there are no live times.
const leon = GtfsFeed(
  id: 'leon',
  name: 'ALESA',
  mode: TransportMode.bus,
  color: Color(0xFF3FC8EB), // The one of its lines in the feed.
  staticBase: '$dataBase/leon',
);

/// City buses of Palencia. Its live times are not GTFS Realtime: see SiriSource.
const palencia = GtfsFeed(
  id: 'palencia',
  name: 'PALBUS',
  mode: TransportMode.bus,
  color: Color(0xFF3FC8EB), // The one of its lines in the feed.
  staticBase: '$dataBase/palencia',
);

/// City buses of Ávila. Its live times are not GTFS Realtime: see SiriSource.
const avila = GtfsFeed(
  id: 'avila',
  name: 'AvilaBus',
  mode: TransportMode.bus,
  color: _avanzaColor,
  staticBase: '$dataBase/avila',
);

/// City buses of Soria. Its live times are not GTFS Realtime: see SiriSource.
const soria = GtfsFeed(
  id: 'soria',
  name: 'Avanza Soria',
  mode: TransportMode.bus,
  color: _avanzaColor,
  staticBase: '$dataBase/soria',
);

/// City buses of Segovia. Its live times are not GTFS Realtime: see SiriSource.
const segovia = GtfsFeed(
  id: 'segovia',
  name: 'Avanza Segovia',
  mode: TransportMode.bus,
  color: _avanzaColor,
  staticBase: '$dataBase/segovia',
);

/// Light purple of Avanza's brand; the dark one looks black on the map.
const _avanzaColor = Color(0xFF844794);

const _renfeLive = kIsWeb ? '$liveProxy/renfe' : 'https://gtfsrt.renfe.com';

/// Cercanías, Proximidad, Regional and Avant trains that stop in the region.
const renfe = GtfsFeed(
  id: 'renfe',
  name: 'Renfe',
  mode: TransportMode.train,
  color: Color(0xFF7A1F6B), // Purple of its brand.
  staticBase: '$dataBase/renfe',
  tripUpdates: ['$_renfeLive/trip_updates.pb', '$_renfeLive/trip_updates_LD.pb'],
  alerts: '$_renfeLive/alerts.pb',
  wrongTimes: {'$_renfeLive/trip_updates_LD.pb'}, // They can be hours off.
);

Future<Uint8List> _get(String url, {Duration timeout = const Duration(seconds: 10)}) async {
  final res = await http.get(Uri.parse(url)).timeout(timeout);
  if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode} from $url');
  return res.bodyBytes;
}

Future<dynamic> getJson(String url, {Duration timeout = const Duration(seconds: 10)}) async =>
    jsonDecode(utf8.decode(await _get(url, timeout: timeout)));

class GtfsSource implements TransitSource {
  final GtfsFeed feed;
  final CatalogCache<GtfsCatalog> _cache;
  GtfsSource(this.feed) : _cache = _cacheOf(feed);

  // Static so that the functions sent to the isolate only capture the feed.
  static CatalogCache<GtfsCatalog> _cacheOf(GtfsFeed feed) => CatalogCache(
    feed.id,
    format: 1,
    version: () async => (await getJson('${feed.staticBase}/version.json'))['version'],
    download: () async => await getJson('${feed.staticBase}/data.json', timeout: const Duration(seconds: 60)),
    parse: GtfsCatalog.new,
  );

  @override
  String get id => feed.id;
  @override
  String get name => feed.name;
  @override
  TransportMode get mode => feed.mode;
  @override
  Color get color => feed.color;

  DateTime? _retryAt;

  /// After a failure, fails at once for a while so it does not hold back the other sources.
  @override
  Future<GtfsCatalog> catalog() async {
    if (_retryAt case final at? when DateTime.now().isBefore(at)) throw Exception('$name is unavailable');
    try {
      return await _cache.load();
    } catch (_) {
      _retryAt = DateTime.now().add(const Duration(seconds: 30));
      rethrow;
    }
  }

  @override
  Future<GtfsSchedule> timetable() async => (await catalog()).schedule;

  @override
  Future<List<Place>> placesInBox(double minLon, double minLat, double maxLon, double maxLat) async => [
    for (final s in (await catalog()).stopsInBox(minLon, minLat, maxLon, maxLat, 500)) Stop(s),
  ];

  final _shapes = <String, Future<List<List<double>>?>>{};

  @override
  Future<List<List<double>>?> routeShape(String routeId) async {
    final shape = (await catalog()).routeById[routeId]?['shape'];
    if (shape == null) return null;
    try {
      return await memoize(
        _shapes,
        shape,
        () async => [
          for (final [lon, lat] in await getJson('${feed.staticBase}/shapes/$shape.json'))
            [(lon as num).toDouble(), (lat as num).toDouble()],
        ],
      );
    } catch (_) {
      return null; // The line is drawn from stop to stop.
    }
  }

  (DateTime, Future<Map<String, TripDelay>>)? _live;

  /// Each request covers a whole network, so they are shared between stops.
  Future<Map<String, TripDelay>> _delays() {
    if (feed.tripUpdates.isEmpty) return Future.value(const {});
    final now = DateTime.now();
    if (_live case (final until, final delays) when now.isBefore(until)) return delays;
    final delays = Future.wait([
      for (final url in feed.tripUpdates)
        _get(url)
            .then(
              (bytes) =>
                  GtfsRealtime.tripUpdates(bytes, DateTime.now(), prefix: id, useTimes: !feed.wrongTimes.contains(url)),
            )
            .catchError((_) => const <String, TripDelay>{}), // The timetable is still useful.
    ]).then((all) => {for (final trips in all) ...trips});
    // A bit less than the favorites refresh (30 s), so each refresh gets new data.
    _live = (now.add(const Duration(seconds: 25)), delays);
    return delays;
  }

  @override
  Future<List<Departure>> departures(String stopId) async {
    final (c, delays) = await (catalog(), _delays()).wait;
    return c.schedule.departures(c, stopId, DateTime.now(), delays);
  }

  @override
  Future<List<LaterDeparture>> laterDepartures(String stopId, Set<String> shown) async {
    final c = await catalog();
    return c.schedule.laterDepartures(c, stopId, DateTime.now(), shown: shown, allShown: true);
  }

  @override
  Future<DayTrips> trips(String routeId, DateTime day) async =>
      (await catalog()).schedule.tripsOn(routeId, isoDate(day));

  @override
  Future<NextService?> nextService(List<String> routeIds, DateTime after, DateTime last) async =>
      (await catalog()).schedule.nextService(routeIds, after, last);

  @override
  Future<List<(Stop, DateTime)>> stopTimes(String routeId, Trip trip, DateTime day) async {
    final c = await catalog();
    return [
      for (final (id, time) in c.schedule.stopTimes(trip.id, isoDate(day)))
        if (c.stopById[id] case final stop?) (Stop(stop), time),
    ];
  }

  @override
  Future<List<Alert>> alerts() async {
    final url = feed.alerts;
    return url == null ? const [] : GtfsRealtime.alerts(await _get(url), DateTime.now(), prefix: id);
  }
}
