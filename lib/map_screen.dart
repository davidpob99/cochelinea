import 'dart:async';
import 'dart:math' show Point;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'catalog.dart';
import 'i18n.dart';
import 'location.dart';
import 'map_filter.dart';
import 'map_style.dart';
import 'planner/place_picker.dart';
import 'planner/planner_screen.dart';
import 'sources/source.dart';
import 'station_icon.dart';
import 'station_sheet.dart';
import 'stop_sheet.dart';
import 'widgets.dart';

const _minZoom = 13.0;
const _busesKey = 'map_buses', _trainsKey = 'map_trains', _bikesKey = 'map_bikes';

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  MapLibreMapController? _map;
  final _stops = <String, Stop>{}, _trainStops = <String, Stop>{};
  final _stations = <String, BikeStation>{};

  /// Images already in the current style.
  final _icons = <String, Future<void>>{};
  Timer? _debounce;
  late final Timer _refresh;
  bool _styleReady = false;
  bool _buses = true, _trains = true, _bikes = true;
  bool _trainsInView = false, _bikesInView = false;
  bool _zoomedOut = true;
  bool _located = false;
  String? _style;

  // Runs again when the language (style) changes.
  Future<void> _onStyleLoaded() async {
    // The trains, on top of the buses.
    for (final name in ['stops', 'trains']) {
      await _map!.addGeoJsonSource(name, {'type': 'FeatureCollection', 'features': []});
      await _map!.addCircleLayer(
        name,
        name,
        const CircleLayerProperties(
          circleColor: '#ffffff',
          circleRadius: 5,
          circleStrokeColor: ['get', 'color'],
          circleStrokeWidth: 5,
        ),
      );
    }
    _icons.clear();
    await _map!.addGeoJsonSource('stations', {'type': 'FeatureCollection', 'features': []});
    await _map!.addSymbolLayer(
      'stations',
      'stations',
      const SymbolLayerProperties(iconImage: ['get', 'icon'], iconAllowOverlap: true, iconIgnorePlacement: true),
    );
    _styleReady = true;
    if (!_located) {
      _located = true;
      _locate();
    } else {
      _loadVisible();
    }
  }

  void _onMapCreated(MapLibreMapController c) {
    _map = c;
    c.onFeatureTapped.add((_, _, id, layerId, _) {
      final i = num.tryParse(id)?.toInt(); // feature id = index; string ids don't survive on Android
      final places = switch (layerId) {
        'stops' => _stops,
        'trains' => _trainStops,
        'stations' => _stations,
        _ => const <String, Place>{},
      };
      if (i == null || i >= places.length) return;
      switch (places.values.elementAt(i)) {
        case final Stop stop:
          showStopSheet(context, stop);
        case final BikeStation station:
          showStationSheet(context, station);
      }
    });
  }

  Future<void> _locate() async {
    try {
      final p = await currentPosition();
      if (p == null) return;
      await _map?.animateCamera(CameraUpdate.newLatLngZoom(LatLng(p.latitude, p.longitude), 15));
    } catch (e) {
      debugPrint('locate: $e');
    }
  }

  void _openPlanner({PlannerPlace? from, PlannerPlace? to}) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => PlannerScreen(from: from, to: to),
    ),
  );

  /// A point held on the map can be either end of a journey.
  void _onPointHeld(LatLng point) {
    final place = PlannerPlace.onMap(point);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.location_pin),
              title: Text(t('Directions to here')),
              onTap: () {
                Navigator.pop(sheet);
                _openPlanner(to: place);
              },
            ),
            ListTile(
              leading: const Icon(Icons.trip_origin),
              title: Text(t('Directions from here')),
              onTap: () {
                Navigator.pop(sheet);
                _openPlanner(from: place);
              },
            ),
          ],
        ),
      ),
    );
  }

  void _onCameraIdle() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), _loadVisible);
  }

  Future<void> _loadVisible() async {
    final zoom = _map?.cameraPosition?.zoom ?? 0;
    setState(() => _zoomedOut = zoom < _minZoom);
    if (_zoomedOut || !_styleReady) return;
    final b = await _map!.getVisibleRegion();
    final found = await Api.placesInBox(
      b.southwest.longitude,
      b.southwest.latitude,
      b.northeast.longitude,
      b.northeast.latitude,
    );
    if (!mounted || !_styleReady) return;
    for (final place in found) {
      switch (place) {
        case Stop():
          (Sources.of(place.id).mode == TransportMode.train ? _trainStops : _stops)[place.id] = place;
        case BikeStation():
          _stations[place.id] = place;
      }
    }
    bool inView(Place p) =>
        p.lat >= b.southwest.latitude &&
        p.lat <= b.northeast.latitude &&
        p.lon >= b.southwest.longitude &&
        p.lon <= b.northeast.longitude;
    setState(() {
      _trainsInView = _trainStops.values.any(inView);
      _bikesInView = _stations.values.any(inView);
    });
    await _draw();
  }

  /// Puts the places on the map, without the kinds the user has hidden.
  Future<void> _draw() async {
    if (!_styleReady) return;
    Map<String, String> color(Stop s) => {'color': cssColor(Sources.of(s.id).color)};
    await _show('stops', _buses ? _stops.values : const <Stop>[], color);
    await _show('trains', _trains ? _trainStops.values : const <Stop>[], color);
    if (!mounted) return;
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    await Future.wait([for (final s in _stations.values) _addIcon(ringSteps(s), pixelRatio)]);
    if (!mounted || !_styleReady) return;
    await _show(
      'stations',
      _bikes ? _stations.values : const <BikeStation>[],
      (s) => {'icon': stationIconName(ringSteps(s))},
    );
  }

  Future<void> _addIcon((int, int) steps, double pixelRatio) {
    final name = stationIconName(steps);
    return _icons[name] ??= stationIcon(steps, pixelRatio).then((png) => _map!.addImage(name, png, false, pixelRatio));
  }

  Future<void> _show<T extends Place>(String source, Iterable<T> places, Map<String, String> Function(T) properties) =>
      _map!.setGeoJsonSource(source, {
        'type': 'FeatureCollection',
        'features': [
          for (final (i, s) in places.indexed)
            {
              'type': 'Feature',
              'id': i,
              'properties': properties(s),
              'geometry': {
                'type': 'Point',
                'coordinates': [s.lon, s.lat],
              },
            },
        ],
      });

  void _loadStyle() => localizedStyle().then((s) {
    if (!mounted || s == _style) return;
    setState(() {
      _style = s;
      _styleReady = false;
    });
  });

  Future<void> _loadFilter() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _buses = prefs.getBool(_busesKey) ?? true;
      _trains = prefs.getBool(_trainsKey) ?? true;
      _bikes = prefs.getBool(_bikesKey) ?? true;
    });
    await _draw();
  }

  /// Applies the new filter and remembers it for the next time.
  void _filterChanged(String key, bool on) {
    _draw();
    SharedPreferences.getInstance().then((p) => p.setBool(key, on));
  }

  @override
  void initState() {
    super.initState();
    _loadFilter();
    _loadStyle();
    lang.addListener(_loadStyle);
    // Bikes change all the time; other tabs keep this screen alive but hidden.
    _refresh = Timer.periodic(const Duration(seconds: 30), (_) {
      if (_styleReady && !_zoomedOut && Visibility.of(context)) _loadVisible();
    });
  }

  @override
  void dispose() {
    lang.removeListener(_loadStyle);
    _debounce?.cancel();
    _refresh.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Scaffold(
      body: Stack(
        children: [
          if (_style != null)
            MapLibreMap(
              styleString: _style!,
              initialCameraPosition: const CameraPosition(target: LatLng(41.65, -4.72), zoom: 7),
              trackCameraPosition: true,
              myLocationEnabled: true,
              attributionButtonPosition: AttributionButtonPosition.topRight,
              // Below the search bar, which would hide them. On web, web/index.html does it.
              attributionButtonMargins: kIsWeb ? null : Point(12, top + 76),
              compassViewMargins: kIsWeb ? null : Point(12, top + 112),
              onMapCreated: _onMapCreated,
              onStyleLoadedCallback: _onStyleLoaded,
              onCameraIdle: _onCameraIdle,
              onMapLongClick: (_, point) => _onPointHeld(point),
            ),
          const Positioned.fill(child: MapModalBlocker()),
          Positioned(
            top: top + (_zoomedOut ? 72 : 160),
            left: 0,
            right: 0,
            child: ValueListenableBuilder(
              valueListenable: CatalogCache.downloading,
              builder: (context, downloading, _) => downloading
                  ? _pill(t('Downloading data…'))
                  : _zoomedOut
                  ? _pill(t('Zoom in to see stops'))
                  : const SizedBox(),
            ),
          ),
          Positioned(
            left: 12,
            right: kIsWeb ? 52 : 12, // On web the compass is always in the corner.
            top: top + 12,
            child: Row(
              spacing: 8,
              children: [
                const MapOverlay(
                  child: Material(color: Colors.white, shape: CircleBorder(), elevation: 2, child: SettingsButton()),
                ),
                Flexible(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: MapOverlay(
                      child: Material(
                        color: Colors.white,
                        elevation: 2,
                        borderRadius: BorderRadius.circular(24),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: _openPlanner,
                          child: Container(
                            height: 48,
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Row(
                              spacing: 12,
                              children: [
                                const Icon(Icons.directions, color: accent),
                                Text(t('Directions'), style: const TextStyle(fontSize: 16)),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (!_zoomedOut)
            Positioned(
              left: 12,
              top: top + 68,
              height: 48,
              child: MapOverlay(
                child: MapFilter(
                  buses: _buses,
                  trains: _trains,
                  bikes: _bikes,
                  hasTrains: _trainsInView,
                  hasBikes: _bikesInView,
                  onBuses: (on) {
                    setState(() => _buses = on);
                    _filterChanged(_busesKey, on);
                  },
                  onTrains: (on) {
                    setState(() => _trains = on);
                    _filterChanged(_trainsKey, on);
                  },
                  onBikes: (on) {
                    setState(() => _bikes = on);
                    _filterChanged(_bikesKey, on);
                  },
                ),
              ),
            ),
          Positioned(
            right: 16,
            bottom: 120,
            child: MapOverlay(
              child: FloatingActionButton(
                backgroundColor: Colors.white,
                shape: const CircleBorder(),
                onPressed: _locate,
                child: const Icon(Icons.my_location, color: Colors.black87),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _pill(String text) => Center(
    child: MapOverlay(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 8)],
        ),
        child: Text(text),
      ),
    ),
  );
}
