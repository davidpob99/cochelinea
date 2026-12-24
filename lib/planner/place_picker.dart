import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import '../api.dart';
import '../i18n.dart';
import '../map_style.dart';
import '../sources/source.dart';
import '../widgets.dart';
import 'planner.dart';

/// An end of a journey.
class PlannerPlace {
  final String name;

  /// Null for the user's location, which is only read when searching.
  final Point? point;
  const PlannerPlace(this.name, this.point);
  PlannerPlace.of(Place p) : this(p.name, (lat: p.lat, lon: p.lon));
  PlannerPlace.onMap(LatLng p) : this(t('Point on the map'), (lat: p.latitude, lon: p.longitude));
  static PlannerPlace get here => PlannerPlace(t('My location'), null);
}

/// Chooses a stop by name, the user's location or a point on the map.
class PlacePicker extends StatefulWidget {
  final String title;
  const PlacePicker(this.title, {super.key});

  @override
  State<PlacePicker> createState() => _PlacePickerState();
}

class _PlacePickerState extends State<PlacePicker> {
  Timer? _debounce;
  Future<List<Place>>? _results;

  void _search(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      final q = text.trim();
      setState(() => _results = q.length < 2 ? null : Api.searchPlaces(q));
    });
  }

  Future<void> _pickOnMap() async {
    final place = await Navigator.push(context, MaterialPageRoute<PlannerPlace>(builder: (_) => const _MapPicker()));
    if (place != null && mounted) Navigator.pop(context, place);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.white,
      centerTitle: true,
      title: Text(widget.title),
    ),
    body: ListView(
      padding: const EdgeInsets.only(bottom: 40),
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            autofocus: true,
            onChanged: _search,
            decoration: InputDecoration(
              hintText: t('Search stop'),
              prefixIcon: const Icon(Icons.search),
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(32), borderSide: BorderSide.none),
            ),
          ),
        ),
        Material(
          color: Colors.white,
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.my_location),
                title: Text(t('My location')),
                onTap: () => Navigator.pop(context, PlannerPlace.here),
              ),
              ListTile(leading: const Icon(Icons.map_outlined), title: Text(t('Choose on the map')), onTap: _pickOnMap),
            ],
          ),
        ),
        if (_results != null)
          FutureBuilder(
            future: _results,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done || !snap.hasData || snap.data!.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.all(24),
                  child: Center(
                    child: snap.connectionState != ConnectionState.done
                        ? const CircularProgressIndicator()
                        : Text(t(snap.hasError ? 'Could not load stop' : 'No results.')),
                  ),
                );
              }
              return Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Material(
                  color: Colors.white,
                  child: Column(
                    children: [
                      for (final p in snap.data!)
                        ListTile(
                          leading: Icon(
                            p is BikeStation ? Icons.directions_bike : Icons.signpost_outlined,
                            color: Sources.owner(p.id).color,
                          ),
                          title: Text(p.name),
                          subtitle: StopSubtitle(p.id, switch (p) {
                            Stop(:final code) || BikeStation(:final code) => code,
                          }),
                          onTap: () => Navigator.pop(context, PlannerPlace.of(p)),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
      ],
    ),
  );
}

/// The map moves under a fixed pin.
class _MapPicker extends StatefulWidget {
  const _MapPicker();

  @override
  State<_MapPicker> createState() => _MapPickerState();
}

class _MapPickerState extends State<_MapPicker> {
  static const _start = CameraPosition(target: LatLng(41.65, -4.72), zoom: 7);
  final _style = localizedStyle();
  MapLibreMapController? _map;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.white,
      centerTitle: true,
      title: Text(t('Choose on the map')),
    ),
    body: Stack(
      children: [
        FutureBuilder(
          future: _style,
          builder: (_, snap) => !snap.hasData
              ? const SizedBox()
              : MapLibreMap(
                  styleString: snap.data!,
                  initialCameraPosition: _start,
                  trackCameraPosition: true,
                  attributionButtonPosition: AttributionButtonPosition.topRight,
                  onMapCreated: (c) => _map = c,
                ),
        ),
        const IgnorePointer(
          child: Center(
            child: Padding(
              padding: EdgeInsets.only(bottom: 48), // The tip of the pin is the point.
              child: Icon(Icons.location_pin, size: 48, color: accent),
            ),
          ),
        ),
        Positioned(
          left: 16,
          right: 16,
          bottom: MediaQuery.paddingOf(context).bottom + 24,
          child: FilledButton(
            onPressed: () => Navigator.pop(context, PlannerPlace.onMap((_map?.cameraPosition ?? _start).target)),
            child: Text(t('Use this point')),
          ),
        ),
      ],
    ),
  );
}
