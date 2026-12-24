import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import '../api.dart';
import '../i18n.dart';
import '../location.dart';
import '../map_style.dart';
import '../sources/source.dart';
import '../widgets.dart';
import 'planner.dart';
import 'saved_places.dart';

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

/// Chooses a saved place, a stop by name, the user's location or a point on the map.
class PlacePicker extends StatefulWidget {
  final String title;

  /// Whether it is to save the place: the saved ones are not offered.
  final bool saving;
  const PlacePicker(this.title, {super.key, this.saving = false});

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
      setState(() {
        _results = q.length < 2 ? null : Api.searchPlaces(q);
      });
    });
  }

  Future<void> _pickOnMap() async {
    final place = await Navigator.push(context, MaterialPageRoute<PlannerPlace>(builder: (_) => const _MapPicker()));
    if (place != null && mounted) Navigator.pop(context, place);
  }

  /// Asks where a place is and keeps it. [old] is the one it replaces.
  Future<SavedPlace?> _savePlace(PlaceKind kind, {SavedPlace? old}) async {
    final title = switch (kind) {
      PlaceKind.home => 'Home',
      PlaceKind.work => 'Work',
      PlaceKind.other => 'Favorite place',
    };
    final chosen = await Navigator.push(
      context,
      MaterialPageRoute<PlannerPlace>(builder: (_) => PlacePicker(old?.name ?? t(title), saving: true)),
    );
    if (chosen == null || !mounted) return null;
    var point = chosen.point;
    if (point == null) {
      final here = await currentPosition().catchError((_) => null);
      if (!mounted) return null;
      if (here == null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(t('Your location is not available. Choose another place.'))));
        return null;
      }
      point = (lat: here.latitude, lon: here.longitude);
    }
    var name = old?.name;
    if (kind == PlaceKind.other && old == null) name = await _askName('');
    if (kind == PlaceKind.other && name == null) return null;
    final place = SavedPlace(kind, point, kind == PlaceKind.other ? name : null);
    PlannerPrefs.instance.save(place, old: old);
    return place;
  }

  /// Null if cancelled or empty.
  Future<String?> _askName(String current) async {
    final name = TextEditingController(text: current);
    final ok = await showAdaptiveDialog<bool>(
      context: context,
      builder: (context) => AlertDialog.adaptive(
        backgroundColor: isIOS(context) ? null : Colors.white,
        title: Text(t('Favorite place')),
        content: adaptiveField(context, name, t('Name'), autofocus: true),
        actions: [
          dialogAction(context, t('Cancel'), () => Navigator.pop(context, false)),
          dialogAction(context, t('Save'), () => Navigator.pop(context, true), primary: true),
        ],
      ),
    );
    final text = name.text.trim();
    return ok == true && text.isNotEmpty ? text : null;
  }

  /// Saves a new place and chooses it.
  Future<void> _add(PlaceKind kind) async {
    final place = await _savePlace(kind);
    if (place != null && mounted) Navigator.pop(context, PlannerPlace(place.name, place.point));
  }

  Future<void> _rename(SavedPlace place) async {
    final name = await _askName(place.name);
    if (name != null) PlannerPrefs.instance.save(SavedPlace(place.kind, place.point, name), old: place);
  }

  Widget _savedPlaces() => ListenableBuilder(
    listenable: PlannerPrefs.instance,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(t('Favorite places')),
        Material(
          color: Colors.white,
          child: Column(
            children: [
              for (final kind in [PlaceKind.home, PlaceKind.work])
                if (PlannerPrefs.instance.of(kind) == null)
                  ListTile(
                    leading: Icon(kind.icon),
                    title: Text(t(kind == PlaceKind.home ? 'Add home' : 'Add work')),
                    trailing: const Icon(Icons.add),
                    onTap: () => _add(kind),
                  ),
              for (final p in PlannerPrefs.instance.places)
                ListTile(
                  leading: Icon(p.kind.icon, color: accent),
                  title: Text(p.name),
                  trailing: MoreButton([
                    if (p.kind == PlaceKind.other) (label: t('Rename'), destructive: false, onTap: () => _rename(p)),
                    (label: t('Change location'), destructive: false, onTap: () => _savePlace(p.kind, old: p)),
                    (label: t('Remove'), destructive: true, onTap: () => PlannerPrefs.instance.remove(p)),
                  ]),
                  onTap: () => Navigator.pop(context, PlannerPlace(p.name, p.point)),
                ),
              ListTile(
                leading: const Icon(Icons.add_location_alt_outlined),
                title: Text(t('Add another place')),
                onTap: () => _add(PlaceKind.other),
              ),
            ],
          ),
        ),
      ],
    ),
  );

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
        if (_results == null && !widget.saving) _savedPlaces(),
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

  Future<void> _locate() async {
    final here = await currentPosition().catchError((_) => null);
    if (here == null) return;
    await _map?.animateCamera(CameraUpdate.newLatLngZoom(LatLng(here.latitude, here.longitude), 16));
  }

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
          right: 16,
          bottom: MediaQuery.paddingOf(context).bottom + 88,
          child: FloatingActionButton(
            backgroundColor: Colors.white,
            shape: const CircleBorder(),
            tooltip: t('My location'),
            onPressed: _locate,
            child: const Icon(Icons.my_location, color: Colors.black87),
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
