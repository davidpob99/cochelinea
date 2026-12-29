import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';

class FavoriteStop {
  final String id, name;
  final String? code;
  FavoriteStop(this.id, this.name, this.code);
}

class Favorites extends ChangeNotifier {
  static final instance = Favorites();
  static const _key = 'favorite_stops';
  static const _linesKey = 'favorite_lines';
  final List<FavoriteStop> stops = [];
  final List<Line> lines = [];

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key), rawLines = prefs.getString(_linesKey);
    if (raw != null) stops.addAll([for (final s in jsonDecode(raw)) FavoriteStop(s['id'], s['name'], s['code'])]);
    if (rawLines != null) lines.addAll([for (final l in jsonDecode(rawLines)) Line(l)]);
    notifyListeners();
  }

  bool has(String id) => stops.any((s) => s.id == id);

  void toggle(String id, String name, String? code) {
    has(id) ? stops.removeWhere((s) => s.id == id) : stops.add(FavoriteStop(id, name, code));
    _stopsChanged();
  }

  /// Puts [shown], some or all of the stops, in its new order. The other stops keep their position.
  void reorder(List<FavoriteStop> shown) {
    final ids = {for (final s in shown) s.id};
    final next = shown.iterator;
    for (final (i, s) in stops.indexed) {
      if (ids.contains(s.id) && next.moveNext()) stops[i] = next.current;
    }
    _stopsChanged();
  }

  void _stopsChanged() {
    notifyListeners();
    SharedPreferences.getInstance().then(
      (p) => p.setString(
        _key,
        jsonEncode([
          for (final s in stops) {'id': s.id, 'name': s.name, 'code': s.code},
        ]),
      ),
    );
  }

  bool hasLine(String id) => lines.any((l) => l.id == id);

  void toggleLine(Line line) {
    hasLine(line.id) ? lines.removeWhere((l) => l.id == line.id) : lines.add(line);
    notifyListeners();
    SharedPreferences.getInstance().then((p) => p.setString(_linesKey, jsonEncode([for (final l in lines) l.json])));
  }
}
