import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:geolocator/geolocator.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import 'api.dart';
import 'catalog.dart';
import 'i18n.dart';
import 'map_style.dart';
import 'stop_sheet.dart';
import 'widgets.dart';

const _minZoom = 13.0;

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  MapLibreMapController? _map;
  final _stops = <String, Stop>{};
  Timer? _debounce;
  bool _zoomedOut = true;
  bool _located = false;
  String? _style;

  // Runs again when the language (style) changes.
  Future<void> _onStyleLoaded() async {
    await _map!.addGeoJsonSource('stops', {'type': 'FeatureCollection', 'features': []});
    await _map!.addCircleLayer(
      'stops',
      'stops',
      const CircleLayerProperties(
        circleColor: '#ffffff',
        circleRadius: 6,
        circleStrokeColor: '#4B0D1A',
        circleStrokeWidth: 3,
      ),
    );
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
      final stop = i == null || i >= _stops.length ? null : _stops.values.elementAt(i);
      if (layerId == 'stops' && stop != null) showStopSheet(context, stop);
    });
  }

  Future<void> _locate() async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return;
      final p = await Geolocator.getCurrentPosition();
      await _map?.animateCamera(CameraUpdate.newLatLngZoom(LatLng(p.latitude, p.longitude), 15));
    } catch (e) {
      debugPrint('locate: $e');
    }
  }

  void _onCameraIdle() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), _loadVisible);
  }

  Future<void> _loadVisible() async {
    final zoom = _map?.cameraPosition?.zoom ?? 0;
    setState(() => _zoomedOut = zoom < _minZoom);
    if (_zoomedOut) return;
    final b = await _map!.getVisibleRegion();
    final found = await Api.stopsInBox(
      b.southwest.longitude,
      b.southwest.latitude,
      b.northeast.longitude,
      b.northeast.latitude,
    );
    for (final s in found) {
      _stops[s.id] = s;
    }
    await _map!.setGeoJsonSource('stops', {
      'type': 'FeatureCollection',
      'features': [
        for (final (i, s) in _stops.values.indexed)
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
  }

  void _loadStyle() => localizedStyle().then((s) => mounted ? setState(() => _style = s) : null);

  @override
  void initState() {
    super.initState();
    _loadStyle();
    lang.addListener(_loadStyle);
  }

  @override
  void dispose() {
    lang.removeListener(_loadStyle);
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Stack(
      children: [
        if (_style != null)
          MapLibreMap(
            styleString: _style!,
            initialCameraPosition: const CameraPosition(target: LatLng(41.65, -4.72), zoom: 7),
            trackCameraPosition: true,
            myLocationEnabled: true,
            attributionButtonPosition: AttributionButtonPosition.topRight,
            onMapCreated: _onMapCreated,
            onStyleLoadedCallback: _onStyleLoaded,
            onCameraIdle: _onCameraIdle,
          ),
        const Positioned.fill(child: MapModalBlocker()),
        Positioned(
          top: MediaQuery.paddingOf(context).top + 72,
          left: 0,
          right: 0,
          child: ValueListenableBuilder(
            valueListenable: Catalog.downloading,
            builder: (context, downloading, _) => downloading
                ? _pill(t('Downloading data…'))
                : _zoomedOut
                ? _pill(t('Zoom in to see stops'))
                : const SizedBox(),
          ),
        ),
        Positioned(
          left: 12,
          top: MediaQuery.paddingOf(context).top + 12,
          child: const MapOverlay(
            child: Material(color: Colors.white, shape: CircleBorder(), elevation: 2, child: SettingsButton()),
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
