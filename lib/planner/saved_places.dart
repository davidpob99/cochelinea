import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../i18n.dart';
import 'planner.dart';

/// Home and work are one of each; the others have the name the user gives them.
enum PlaceKind {
  home(Icons.home_outlined),
  work(Icons.work_outline),
  other(Icons.star_outline);

  final IconData icon;
  const PlaceKind(this.icon);
}

class SavedPlace {
  final PlaceKind kind;
  final String? _name;
  final Point point;
  const SavedPlace(this.kind, this.point, [this._name]);

  SavedPlace.fromJson(Map j)
    : kind = PlaceKind.values.asNameMap()[j['kind']] ?? PlaceKind.other,
      _name = j['name'],
      point = (lat: (j['lat'] as num).toDouble(), lon: (j['lon'] as num).toDouble());

  Map<String, dynamic> toJson() => {'kind': kind.name, 'name': _name, 'lat': point.lat, 'lon': point.lon};

  String get name => switch (kind) {
    PlaceKind.home => t('Home'),
    PlaceKind.work => t('Work'),
    PlaceKind.other => _name ?? '',
  };
}

/// What the planner remembers, only on the device: the user's places and whether to use bikes.
class PlannerPrefs extends ChangeNotifier {
  static final instance = PlannerPrefs();
  static const _placesKey = 'planner_places', _bikesKey = 'planner_bikes';

  final List<SavedPlace> places = [];
  bool _bikes = true;

  bool get bikes => _bikes;
  set bikes(bool on) {
    _bikes = on;
    notifyListeners();
    SharedPreferences.getInstance().then((p) => p.setBool(_bikesKey, on));
  }

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_placesKey);
    places.clear();
    if (raw != null) places.addAll([for (final p in jsonDecode(raw)) SavedPlace.fromJson(p)]);
    _sort();
    _bikes = prefs.getBool(_bikesKey) ?? true;
    notifyListeners();
  }

  SavedPlace? of(PlaceKind kind) => places.where((p) => p.kind == kind).firstOrNull;

  /// Adds [place] in place of [old], or of the previous home or work.
  void save(SavedPlace place, {SavedPlace? old}) {
    final replaced = old ?? (place.kind == PlaceKind.other ? null : of(place.kind));
    final i = replaced == null ? -1 : places.indexOf(replaced);
    i < 0 ? places.add(place) : places[i] = place;
    _changed();
  }

  void remove(SavedPlace place) {
    places.remove(place);
    _changed();
  }

  /// Home, work and then the others as they were added.
  void _sort() {
    final sorted = [for (final kind in PlaceKind.values) ...places.where((p) => p.kind == kind)];
    places
      ..clear()
      ..addAll(sorted);
  }

  void _changed() {
    _sort();
    notifyListeners();
    SharedPreferences.getInstance().then((p) => p.setString(_placesKey, jsonEncode(places)));
  }
}
