import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:geolocator/geolocator.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import 'api.dart';
import 'catalog.dart';
import 'i18n.dart';
import 'map_style.dart';
import 'sources/source.dart';
import 'stop_sheet.dart';
import 'theme.dart';
import 'widgets.dart';

const _minZoom = 13.0;

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  MapLibreMapController? _map;
  final _places = <String, Place>{};
  Timer? _debounce;
  bool _zoomedOut = true;
  bool _located = false;
  String? _style;
  Brightness? _brightness;

  // Runs again when the language or the theme (style) changes.
  Future<void> _onStyleLoaded() async {
    await _map!.addGeoJsonSource('stops', {'type': 'FeatureCollection', 'features': []});
    await _map!.addCircleLayer(
      'stops',
      'stops',
      const CircleLayerProperties(
        circleColor: '#ffffff',
        circleRadius: 5,
        circleStrokeColor: ['get', 'color'],
        circleStrokeWidth: 5,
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
      final place = i == null || i >= _places.length ? null : _places.values.elementAt(i);
      if (layerId != 'stops' || place == null) return;
      switch (place) {
        case Stop():
          showStopSheet(context, place);
      }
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
    final found = await Api.placesInBox(
      b.southwest.longitude,
      b.southwest.latitude,
      b.northeast.longitude,
      b.northeast.latitude,
    );
    for (final s in found) {
      _places[s.id] = s;
    }
    await _map!.setGeoJsonSource('stops', {
      'type': 'FeatureCollection',
      'features': [
        for (final (i, s) in _places.values.indexed)
          {
            'type': 'Feature',
            'id': i,
            'properties': {'color': cssColor(visibleColor(Sources.of(s.id).color, _brightness!))},
            'geometry': {
              'type': 'Point',
              'coordinates': [s.lon, s.lat],
            },
          },
      ],
    });
  }

  Future<void> _loadStyle() async {
    final brightness = _brightness!, language = lang.value;
    final style = await localizedStyle(brightness);
    // The theme or the language may have changed meanwhile.
    if (mounted && brightness == _brightness && language == lang.value) setState(() => _style = style);
  }

  @override
  void initState() {
    super.initState();
    lang.addListener(_loadStyle);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final brightness = Theme.brightnessOf(context);
    if (brightness == _brightness) return;
    _brightness = brightness;
    _loadStyle();
  }

  @override
  void dispose() {
    lang.removeListener(_loadStyle);
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: AnnotatedRegion(
      value: Theme.brightnessOf(context) == Brightness.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Stack(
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
          Positioned(
            top: MediaQuery.paddingOf(context).top + 72,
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
            top: MediaQuery.paddingOf(context).top + 12,
            child: Material(
              color: context.colors.surface,
              shape: const CircleBorder(),
              elevation: 2,
              child: const SettingsButton(),
            ),
          ),
          Positioned(
            right: 16,
            bottom: 120,
            child: FloatingActionButton(
              backgroundColor: context.colors.surface,
              shape: const CircleBorder(),
              onPressed: _locate,
              child: Icon(Icons.my_location, color: context.colors.onSurface),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _pill(String text) => Center(
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 8)],
      ),
      child: Text(text),
    ),
  );
}
