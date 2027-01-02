import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:maplibre_gl/maplibre_gl.dart' hide Line;
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../i18n.dart';
import '../map_style.dart';
import '../station_icon.dart';
import '../station_sheet.dart';
import '../stop_sheet.dart';
import '../widgets.dart';
import 'planner.dart';
import 'planner_screen.dart';
import 'timetables.dart';

/// Part of a route's [shape] ([lon, lat] pairs) between two of its stops, or null if it does
/// not go by them in that order.
List<List<double>>? clipShape(List<List<double>> shape, Point from, Point to) {
  int nearest(Point p, int start) {
    var best = -1;
    var distance = double.infinity;
    for (var i = start; i < shape.length; i++) {
      final d = metres(p, (lat: shape[i][1], lon: shape[i][0]));
      if (d < distance) (best, distance) = (i, d);
    }
    return distance <= 500 ? best : -1;
  }

  final a = nearest(from, 0);
  final b = a < 0 ? -1 : nearest(to, a);
  return b <= a ? null : shape.sublist(a, b + 1);
}

/// One way to go, on the map and step by step.
class ItineraryScreen extends StatefulWidget {
  final Itinerary itinerary;
  final Journeys journeys;
  const ItineraryScreen(this.itinerary, this.journeys, {super.key});

  @override
  State<ItineraryScreen> createState() => _ItineraryScreenState();
}

class _ItineraryScreenState extends State<ItineraryScreen> {
  final _style = localizedStyle();
  final _expanded = <RideLeg>{};
  late final _paths = Future.wait([for (final leg in widget.itinerary.legs) _path(leg)]);

  Stop _stop(String id) => widget.journeys.stops[id]!;
  Color _color(RideLeg leg) => widget.journeys.lines[leg.routeId]?.color ?? accent;

  Future<List<List<double>>> _path(Leg leg) async {
    switch (leg) {
      case WalkLeg(:final from, :final to) || BikeLeg(:final from, :final to):
        return [
          [from.lon, from.lat],
          [to.lon, to.lat],
        ];
      case RideLeg(:final stops):
        final first = _stop(stops.first.$1), last = _stop(stops.last.$1);
        final shape = await Api.routeShape(leg.routeId).catchError((_) => null);
        final clipped = shape == null
            ? null
            : clipShape(shape, (lat: first.lat, lon: first.lon), (lat: last.lat, lon: last.lon));
        return clipped ??
            [
              for (final (id, _) in stops) [_stop(id).lon, _stop(id).lat],
            ];
    }
  }

  Future<void> _draw(MapLibreMapController map) async {
    final paths = await _paths;
    if (!mounted) return;
    for (final (i, leg) in widget.itinerary.legs.indexed) {
      await map.addGeoJsonSource('leg$i', {
        'type': 'FeatureCollection',
        'features': [
          {
            'type': 'Feature',
            'properties': {},
            'geometry': {'type': 'LineString', 'coordinates': paths[i]},
          },
        ],
      });
      await map.addLineLayer('leg$i', 'leg$i', switch (leg) {
        WalkLeg() => const LineLayerProperties(lineColor: '#666666', lineWidth: 4, lineDasharray: [1, 1]),
        BikeLeg() => LineLayerProperties(
          lineColor: cssColor(mechanicalBikeColor),
          lineWidth: 5,
          lineDasharray: const [2, 1],
        ),
        RideLeg() => LineLayerProperties(lineColor: cssColor(_color(leg)), lineWidth: 5),
      });
    }
    final ends = [paths.first.first, for (final p in paths) p.last];
    await map.addGeoJsonSource('ends', {
      'type': 'FeatureCollection',
      'features': [
        for (final p in ends)
          {
            'type': 'Feature',
            'properties': {},
            'geometry': {'type': 'Point', 'coordinates': p},
          },
      ],
    });
    await map.addCircleLayer(
      'ends',
      'ends',
      const CircleLayerProperties(
        circleColor: '#ffffff',
        circleRadius: 5,
        circleStrokeColor: '#333333',
        circleStrokeWidth: 2,
      ),
    );
    final all = paths.expand((p) => p);
    final lons = all.map((c) => c[0]), lats = all.map((c) => c[1]);
    await map.moveCamera(
      CameraUpdate.newLatLngBounds(
        LatLngBounds(
          southwest: LatLng(lats.reduce(math.min), lons.reduce(math.min)),
          northeast: LatLng(lats.reduce(math.max), lons.reduce(math.max)),
        ),
        left: 40,
        right: 40,
        top: 40,
        bottom: 40,
      ),
    );
  }

  MapLibreMapController? _map;

  @override
  Widget build(BuildContext context) {
    final i = widget.itinerary;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        centerTitle: true,
        title: Text('${hhmm(i.start)} → ${hhmm(i.end)} (${formatDuration(i.duration)})'),
      ),
      body: ListView(
        padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 40),
        children: [
          SizedBox(
            height: 300,
            child: Stack(
              children: [
                FutureBuilder(
                  future: _style,
                  builder: (_, snap) => !snap.hasData
                      ? const SizedBox()
                      : MapLibreMap(
                          styleString: snap.data!,
                          initialCameraPosition: const CameraPosition(target: LatLng(41.65, -4.72), zoom: 7),
                          myLocationEnabled: true,
                          onMapCreated: (c) => _map = c,
                          onStyleLoadedCallback: () => _draw(_map!),
                          attributionButtonPosition: AttributionButtonPosition.bottomLeft,
                          gestureRecognizers: {Factory(EagerGestureRecognizer.new)},
                        ),
                ),
                const Positioned.fill(child: MapModalBlocker()),
              ],
            ),
          ),
          const SizedBox(height: 12),
          for (final leg in i.legs)
            switch (leg) {
              WalkLeg() => _walk(leg),
              BikeLeg() => _bike(leg),
              RideLeg() => _ride(leg),
            },
          _row(hhmm(i.end), const Icon(Icons.location_pin, color: accent), Text(t('Arrival'), style: _bold)),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: Text(
              t('Scheduled times, without delays. Walks and bike rides are estimated in a straight line.'),
              style: const TextStyle(color: Colors.black54),
            ),
          ),
        ],
      ),
    );
  }

  static const _bold = TextStyle(fontSize: 17, fontWeight: FontWeight.w600);

  Widget _row(String time, Widget icon, Widget child, {VoidCallback? onTap}) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      child: Row(
        children: [
          SizedBox(
            width: 56,
            child: Text(time, style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
          SizedBox(width: 40, child: Center(child: icon)),
          const SizedBox(width: 12),
          Expanded(child: child),
        ],
      ),
    ),
  );

  BikeStation _station(String id) => widget.journeys.stations[id]!;

  String _walkTo(WalkLeg leg) => switch (leg) {
    WalkLeg(:final toStop?) => '${t('Walk to')} ${_stop(toStop).name}',
    WalkLeg(:final toStation?) => '${t('Walk to the bike station')} ${_station(toStation).name}',
    _ => t('Walk to the destination'),
  };

  Widget _bike(BikeLeg leg) {
    // Bikes and docks change: say how many there are only if one is about to get there.
    final soon = leg.start.difference(DateTime.now()) < bikesReliable;
    Widget station(DateTime time, BikeStation s, String action, String state) => _row(
      hhmm(time),
      const Icon(Icons.circle, size: 14, color: mechanicalBikeColor),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$action ${s.name}', style: _bold),
          Text(state, style: const TextStyle(color: Colors.black54)),
        ],
      ),
      onTap: () => showStationSheet(context, s),
    );
    final from = _station(leg.fromStation), to = _station(leg.toStation);
    return Column(
      children: [
        station(
          leg.start,
          from,
          t('Take a bike at'),
          soon
              ? '${from.mechanical} ${t('mechanical')} · ${from.electric} ${t('electric')}'
              : t('Check then if there are bikes'),
        ),
        _row(
          '',
          const Icon(Icons.directions_bike, color: mechanicalBikeColor),
          Text('BIKI (${formatDuration(leg.end.difference(leg.start))}, ${formatDistance(leg.distance)})'),
        ),
        station(
          leg.end,
          to,
          t('Return it at'),
          soon ? '${to.docks} ${t('free docks')}' : t('Check then if there are free docks'),
        ),
      ],
    );
  }

  Widget _walk(WalkLeg leg) => _row(
    hhmm(leg.start),
    const Icon(Icons.directions_walk, color: Colors.black54),
    Text(
      '${_walkTo(leg)}'
      ' (${formatDuration(leg.end.difference(leg.start))}, ${formatDistance(leg.distance)})',
    ),
  );

  Widget _ride(RideLeg leg) {
    final line = widget.journeys.lines[leg.routeId];
    final headsign = leg.headsign ?? line?.name;
    final between = leg.stops.sublist(1, leg.stops.length - 1);
    Widget stop(String id, DateTime time, {bool end = false}) => _row(
      hhmm(time),
      Icon(end ? Icons.circle : Icons.circle_outlined, size: end ? 14 : 10, color: _color(leg)),
      Text(_stop(id).name, style: end ? _bold : null),
      onTap: () => showStopSheet(context, _stop(id)), // With its live times.
    );
    return Column(
      children: [
        stop(leg.stops.first.$1, leg.start, end: true),
        _row(
          '',
          line == null
              ? const Icon(Icons.directions_bus)
              : LineBadge(line.code, line.color, textColor: line.textColor, size: 36),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (headsign != null) Text(headsign),
              Text(
                [
                  formatDuration(leg.end.difference(leg.start)),
                  if (between.isNotEmpty) '${between.length} ${t('stops in between')}',
                ].join(' · '),
                style: const TextStyle(color: Colors.black54),
              ),
            ],
          ),
          onTap: between.isEmpty
              ? null
              : () => setState(() {
                  if (!_expanded.remove(leg)) _expanded.add(leg);
                }),
        ),
        if (_expanded.contains(leg))
          for (final (id, time) in between) stop(id, time),
        stop(leg.stops.last.$1, leg.end, end: true),
      ],
    );
  }
}
