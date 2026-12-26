import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import '../api.dart';
import '../i18n.dart';
import '../location.dart';
import '../map_style.dart';
import '../widgets.dart';
import 'addresses.dart';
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

/// Chooses a saved place, an address, the user's location or a point on the map.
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
  Future<List<Address>>? _results;

  /// The chosen address while its place is asked for.
  Address? _locating;

  void _search(String text) {
    _debounce?.cancel();
    _locating = null;
    _debounce = Timer(const Duration(milliseconds: 500), () {
      final q = text.trim();
      setState(() {
        // Ignored here because it can fail before the screen listens to it, which shows the error.
        _results = q.length < 4 ? null : (Addresses.search(q)..ignore());
      });
    });
  }

  Future<void> _chooseAddress(Address address) async {
    if (_locating != null) return;
    setState(() => _locating = address);
    Point? point;
    try {
      point = await Addresses.locate(address);
    } catch (e) {
      debugPrint('address: $e');
    }
    // The user may have typed again or left meanwhile.
    if (!mounted || _locating != address) return;
    setState(() => _locating = null);
    if (ModalRoute.of(context)?.isCurrent != true) return;
    if (point == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(t('Could not find where it is. Choose it on the map.'))));
      return;
    }
    Navigator.pop(context, PlannerPlace(address.fullName, point));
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

  Widget _found() => FutureBuilder(
    future: _results,
    builder: (_, snap) {
      if (snap.connectionState != ConnectionState.done) return _note(const CircularProgressIndicator());
      if (snap.hasError) return _note(Text(t('Could not load addresses')));
      if (snap.data!.isEmpty) return _note(Text(t('No results.')));
      return Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Material(
          color: Colors.white,
          child: Column(children: _addressTiles(snap.data!)),
        ),
      );
    },
  );

  Widget _note(Widget child) => Padding(padding: const EdgeInsets.all(24), child: Center(child: child));

  List<Widget> _addressTiles(List<Address> addresses) => [
    for (final a in addresses)
      ListTile(
        leading: const Icon(Icons.location_on_outlined),
        title: Text(a.name),
        subtitle: a.area.isEmpty ? null : Text(a.area),
        trailing: _locating == a
            ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
            : null,
        onTap: () => _chooseAddress(a),
      ),
    // Its license asks for this next to the data.
    const Padding(
      padding: EdgeInsets.all(12),
      child: Text('CartoCiudad CC-BY 4.0 scne.es', style: TextStyle(fontSize: 12, color: Colors.black54)),
    ),
  ];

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
              hintText: t('Search address'),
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
        if (_results != null) _found(),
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
          child: MapOverlay(
            child: FloatingActionButton(
              backgroundColor: Colors.white,
              shape: const CircleBorder(),
              tooltip: t('My location'),
              onPressed: _locate,
              child: const Icon(Icons.my_location, color: Colors.black87),
            ),
          ),
        ),
        Positioned(
          left: 16,
          right: 16,
          bottom: MediaQuery.paddingOf(context).bottom + 24,
          child: MapOverlay(
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.pop(context, PlannerPlace.onMap((_map?.cameraPosition ?? _start).target)),
                child: Text(t('Use this point')),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
