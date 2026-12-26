import 'dart:ui';

import '../catalog.dart';
import '../models.dart';
import 'gtfs_source.dart';
import 'source.dart';

const _feeds = 'https://valladolid.publicbikesystem.net/customer/gbfs/v3.0';

/// Public bikes of Valladolid, from their open GBFS 3.0 feeds.
class BikiSource implements StationSource {
  final Future<dynamic> Function(String feed) _fetch;

  /// [fetch] gets a feed by name; replaceable in tests.
  BikiSource({Future<dynamic> Function(String feed)? fetch})
    : _fetch = fetch ?? ((feed) => getJson('$_feeds/$feed', timeout: const Duration(seconds: 6)));

  @override
  String get id => 'biki';
  @override
  String get name => 'BIKI';
  @override
  TransportMode get mode => TransportMode.bike;
  @override
  Color get color => const Color(0xFFFF6720);

  final _fixed = <String, Future<dynamic>>{};
  (DateTime, Future<List<BikeStation>>)? _live;

  /// One request covers the whole network, so it is shared between screens. A failure is kept too,
  /// so that it does not hold back the other sources.
  @override
  Future<List<BikeStation>> stations() {
    final now = DateTime.now();
    if (_live case (final until, final stations) when now.isBefore(until)) return stations;
    final stations = _load();
    // A bit less than the screens' refresh (30 s), so each refresh gets new data.
    _live = (now.add(const Duration(seconds: 25)), stations);
    return stations;
  }

  Future<List<BikeStation>> _load() async {
    // Names, places and kinds of bike hardly change: once per session.
    Future<dynamic> fixed(String feed) => memoize(_fixed, feed, () => _fetch(feed));
    final [info, types, status] = await Future.wait([
      fixed('station_information'),
      fixed('vehicle_types'),
      _fetch('station_status'),
    ]);
    return parseStations(info, types, status, prefix: id);
  }

  @override
  Future<List<Place>> placesInBox(double minLon, double minLat, double maxLon, double maxLat) async => [
    for (final s in await stations())
      if (s.lat >= minLat && s.lat <= maxLat && s.lon >= minLon && s.lon <= maxLon) s,
  ];

  @override
  Future<List<BikeStation>> searchStations(String q) async {
    final fq = fold(q);
    return [
      for (final s in await stations())
        if (s.code == q || fold(s.name).contains(fq)) s,
    ];
  }
}

/// Joins the three GBFS feeds. Stations without a status are left out: their bikes are unknown.
List<BikeStation> parseStations(Map info, Map types, Map status, {required String prefix}) {
  final electric = <String>{}, bikes = <String>{};
  for (final v in types['data']['vehicle_types']) {
    if (v['form_factor'] != 'bicycle' && v['form_factor'] != 'cargo_bicycle') continue;
    bikes.add(v['vehicle_type_id']);
    if (v['propulsion_type'] != 'human') electric.add(v['vehicle_type_id']);
  }
  final statusOf = {for (final s in status['data']['stations']) s['station_id']: s};
  final stations = <BikeStation>[];
  for (final s in info['data']['stations']) {
    final now = statusOf[s['station_id']];
    if (now == null) continue;
    var mechanicalCount = 0, electricCount = 0;
    for (final v in now['vehicle_types_available'] ?? const []) {
      final type = v['vehicle_type_id'], count = (v['count'] as num).toInt();
      if (electric.contains(type)) {
        electricCount += count;
      } else if (bikes.contains(type)) {
        mechanicalCount += count;
      }
    }
    // The public number comes inside the name: "001 Fuente Dorada".
    final name = _spanish(s['name']);
    final numbered = RegExp(r'^0*(\d+)\s+(.+)$').firstMatch(name);
    final installed = now['is_installed'] ?? true;
    stations.add(
      BikeStation(
        id: '$prefix:${s['station_id']}',
        name: numbered?[2] ?? name,
        code: numbered?[1],
        lat: (s['lat'] as num).toDouble(),
        lon: (s['lon'] as num).toDouble(),
        mechanical: mechanicalCount,
        electric: electricCount,
        docks: (now['num_docks_available'] as num?)?.toInt() ?? 0,
        renting: installed && (now['is_renting'] ?? true),
        returning: installed && (now['is_returning'] ?? true),
      ),
    );
  }
  return stations;
}

String _spanish(List texts) =>
    (texts.firstWhere((t) => t['language'] == 'es', orElse: () => texts.first)['text'] as String).trim();
