import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:maplibre_gl/maplibre_gl.dart' hide Line;

import 'api.dart';
import 'line_type.dart';
import 'map_style.dart';
import 'operator_sheet.dart';
import 'schedule_sheet.dart';
import 'stop_sheet.dart';
import 'i18n.dart';
import 'sources/source.dart';
import 'widgets.dart';

class LineScreen extends StatefulWidget {
  final Line line;

  /// The direction to open; the first one if null or not of this line.
  final String? routeId;
  const LineScreen(this.line, {this.routeId, super.key});

  @override
  State<LineScreen> createState() => _LineScreenState();
}

class _LineScreenState extends State<LineScreen> {
  List<BusRoute> _routes = [];
  BusRoute? _route;
  List<Stop>? _stops;
  MapLibreMapController? _map;
  bool _styleReady = false;
  final _selectedDirection = GlobalKey();
  final _style = localizedStyle();

  /// Only for Buscyl: in the other networks it is the network itself.
  Operator? _operator;

  @override
  void initState() {
    super.initState();
    Api.routes(widget.line.id).then((r) {
      if (!mounted) return;
      if (r.isNotEmpty) _selectRoute(r.firstWhere((r) => r.id == widget.routeId, orElse: () => r.first));
      setState(() => _routes = r);
      // It can be out of sight in the toggle when the line has many.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_selectedDirection.currentContext case final selected?) Scrollable.ensureVisible(selected, alignment: 0.5);
      });
    });
    if (Sources.of(widget.line.id) == Sources.buscyl) {
      Api.operatorOf(widget.line).then((o) {
        if (mounted) setState(() => _operator = o);
      }).ignore();
    }
  }

  Future<void> _selectRoute(BusRoute r) async {
    setState(() {
      _route = r;
      _stops = null;
    });
    final res = await (Api.routeStops(r.id), Api.routeShape(r.id)).wait;
    if (!mounted || _route != r) return;
    setState(() => _stops = res.$1);
    _drawRoute(
      res.$2 ??
          [
            for (final s in res.$1) [s.lon, s.lat],
          ],
    );
  }

  List<List<double>> _pendingShape = [];

  Future<void> _drawRoute(List<List<double>> coords) async {
    _pendingShape = coords;
    if (!_styleReady || coords.isEmpty) return;
    final stops = _stops ?? [];
    await _map!.setGeoJsonSource('route', {
      'type': 'FeatureCollection',
      'features': [
        {
          'type': 'Feature',
          'properties': {},
          'geometry': {'type': 'LineString', 'coordinates': coords},
        },
        for (final (i, s) in stops.indexed)
          {
            'type': 'Feature',
            'id': i,
            'properties': {},
            'geometry': {
              'type': 'Point',
              'coordinates': [s.lon, s.lat],
            },
          },
      ],
    });
    final lons = coords.map((c) => c[0]), lats = coords.map((c) => c[1]);
    await _map!.moveCamera(
      CameraUpdate.newLatLngBounds(
        LatLngBounds(
          southwest: LatLng(lats.reduce(min), lons.reduce(min)),
          northeast: LatLng(lats.reduce(max), lons.reduce(max)),
        ),
        left: 40,
        right: 40,
        top: 100,
        bottom: 40,
      ),
    );
  }

  void _onMapCreated(MapLibreMapController c) {
    _map = c;
    c.onFeatureTapped.add((_, _, id, layerId, _) {
      final i = num.tryParse(id)?.toInt(); // feature id = index; string ids don't survive on Android
      final stops = _stops ?? [];
      if (layerId == 'route-stops' && i != null && i < stops.length) showStopSheet(context, stops[i]);
    });
  }

  Future<void> _onStyleLoaded() async {
    final color = cssColor(widget.line.color);
    await _map!.addGeoJsonSource('route', {'type': 'FeatureCollection', 'features': []});
    await _map!.addLineLayer(
      'route',
      'route-line',
      LineLayerProperties(lineColor: color, lineWidth: 5),
      filter: [
        '==',
        ['geometry-type'],
        'LineString',
      ],
    );
    await _map!.addCircleLayer(
      'route',
      'route-stops',
      CircleLayerProperties(circleColor: '#ffffff', circleRadius: 5, circleStrokeColor: color, circleStrokeWidth: 2),
      filter: [
        '==',
        ['geometry-type'],
        'Point',
      ],
    );
    _styleReady = true;
    _drawRoute(_pendingShape);
  }

  @override
  Widget build(BuildContext context) {
    final line = widget.line;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        centerTitle: true,
        toolbarHeight: 72,
        title: LineBadge(line.code, line.color, textColor: line.textColor, size: 60),
        actions: [FavoriteLineStar(line), const SizedBox(width: 8)],
      ),
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Column(
                children: [
                  Text(
                    line.name,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
                  ),
                  if (_operator case final operator?)
                    TextButton.icon(
                      onPressed: () => showOperatorSheet(context, operator),
                      style: TextButton.styleFrom(foregroundColor: accent),
                      iconAlignment: IconAlignment.end,
                      icon: const Icon(Icons.info_outline, size: 18),
                      label: Text(operator.name, textAlign: TextAlign.center),
                    )
                  else
                    const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
                    child: Text(lineGroup(line).label),
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 320,
              child: Stack(
                children: [
                  FutureBuilder(
                    future: _style,
                    builder: (_, snap) => !snap.hasData
                        ? const SizedBox()
                        : MapLibreMap(
                            styleString: snap.data!,
                            initialCameraPosition: const CameraPosition(target: LatLng(41.65, -4.72), zoom: 7),
                            onMapCreated: _onMapCreated,
                            onStyleLoadedCallback: _onStyleLoaded,
                            attributionButtonPosition: AttributionButtonPosition.bottomLeft,
                            gestureRecognizers: {Factory(EagerGestureRecognizer.new)},
                          ),
                  ),
                  const Positioned.fill(child: MapModalBlocker()),
                  if (_routes.length > 1)
                    Positioned(top: 12, left: 12, right: 12, child: MapOverlay(child: _directionToggle())),
                ],
              ),
            ),
          ),
          // Below the direction toggle: each direction has its own timetable.
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: FilledButton.icon(
                onPressed: _route == null ? null : () => showScheduleSheet(context, _route!),
                style: FilledButton.styleFrom(
                  backgroundColor: bg,
                  foregroundColor: Colors.black87,
                  alignment: Alignment.centerLeft,
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                icon: const Icon(Icons.schedule),
                label: Text(t('Timetable')),
              ),
            ),
          ),
          SliverToBoxAdapter(child: SectionHeader(t('Stops'))),
          if (_stops == null)
            const SliverToBoxAdapter(child: Center(child: CircularProgressIndicator()))
          else
            SliverList.builder(
              itemCount: _stops!.length,
              itemBuilder: (_, i) => _StopRow(_stops![i], line.color, first: i == 0, last: i == _stops!.length - 1),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 40)),
        ],
      ),
    );
  }

  Widget _directionToggle() => Container(
    height: 56,
    decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(28)),
    // Not a ListView, which only builds the directions in sight.
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.all(4),
      child: Row(
        children: [
          for (final r in _routes)
            GestureDetector(
              key: r == _route ? _selectedDirection : null,
              onTap: () => _selectRoute(r),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                alignment: Alignment.center,
                constraints: const BoxConstraints(maxWidth: 220),
                decoration: BoxDecoration(color: r == _route ? accent : null, borderRadius: BorderRadius.circular(24)),
                child: Text(
                  r.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: r == _route ? Colors.white : Colors.black54,
                    fontWeight: r == _route ? FontWeight.bold : null,
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class _StopRow extends StatelessWidget {
  final Stop stop;
  final Color color;
  final bool first, last;
  const _StopRow(this.stop, this.color, {required this.first, required this.last});

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: () => showStopSheet(context, stop),
    child: IntrinsicHeight(
      child: Row(
        children: [
          const SizedBox(width: 20),
          SizedBox(
            width: 28,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Column(
                  children: [
                    Expanded(child: Container(width: 6, color: first ? Colors.transparent : color)),
                    Expanded(child: Container(width: 6, color: last ? Colors.transparent : color)),
                  ],
                ),
                Container(
                  width: first || last ? 24 : 16,
                  height: first || last ? 24 : 16,
                  decoration: BoxDecoration(
                    color: first || last ? color : Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(color: color, width: 3),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Text(stop.name, style: const TextStyle(fontSize: 17)),
            ),
          ),
          FavoriteStar(stop.id, stop.name, stop.code),
          const SizedBox(width: 8),
        ],
      ),
    ),
  );
}
