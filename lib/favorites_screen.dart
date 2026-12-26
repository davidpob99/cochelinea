import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'i18n.dart';
import 'departures.dart';
import 'favorites.dart';
import 'line_screen.dart';
import 'sources/source.dart';
import 'station_sheet.dart';
import 'stop_sheet.dart';
import 'widgets.dart';

class FavoritesScreen extends StatefulWidget {
  const FavoritesScreen({super.key});

  @override
  State<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends State<FavoritesScreen> {
  final _expanded = <String>{};
  int _refresh = 0;
  DataSource? _source; // null = all
  String _query = '';
  Timer? _searchDebounce;
  Future<(List<Place>, List<Line>)>? _results;

  void _search(String q) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 300), () {
      setState(() {
        _query = q.trim();
        _results = _query.length < 2 ? null : (Api.searchPlaces(_query), Api.lines(q: _query)).wait;
      });
    });
  }

  final _data = <String, Future<(List<Departure>, Map<String, Line>)>>{};
  final _stations = <String, Future<BikeStation>>{};
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _reload());
  }

  void _selectSource(DataSource? s) => setState(() => _source = s);

  /// Sources of the listed items, and the chosen one if it is still among them.
  (List<DataSource>, DataSource?) _sourcesIn(Iterable<String> ids) {
    final sources = sourcesOf(ids);
    return (sources, sources.contains(_source) ? _source : null);
  }

  void _reload() => setState(() {
    _refresh++;
    _data.clear();
    _stations.clear();
  });

  @override
  void dispose() {
    _timer.cancel();
    _searchDebounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppHeader(
      action: IconButton(icon: const Icon(Icons.refresh), onPressed: _reload),
    ),
    body: ListenableBuilder(
      listenable: Favorites.instance,
      builder: (context, _) {
        final all = Favorites.instance.stops;
        final (sources, source) = _sourcesIn(all.map((s) => s.id));
        final stops = [
          for (final s in all)
            if (source == null || Sources.owner(s.id) == source) s,
        ];
        return ReorderableListView(
          padding: const EdgeInsets.only(bottom: 120),
          buildDefaultDragHandles: false,
          onReorderStart: (_) => HapticFeedback.mediumImpact(),
          onReorderItem: (from, to) => Favorites.instance.reorder(
            [...stops]
              ..removeAt(from)
              ..insert(to, stops[from]),
          ),
          header: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
                child: TextField(
                  onChanged: _search,
                  decoration: InputDecoration(
                    hintText: t('Search line, stop or station'),
                    prefixIcon: const Icon(Icons.search),
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(32), borderSide: BorderSide.none),
                  ),
                ),
              ),
              if (_results != null)
                ..._searchResults()
              else ...[
                SourceFilter(sources, source, _selectSource),
                SectionHeader(t('My favorites')),
                if (stops.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(t('Tap the star on a stop to add it here.'), textAlign: TextAlign.center),
                  ),
              ],
            ],
          ),
          children: [
            if (_results == null)
              for (final (i, s) in stops.indexed)
                Padding(
                  key: ValueKey(s.id),
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Material(
                    color: Colors.white,
                    child: Column(
                      children: [
                        ReorderableDelayedDragStartListener(
                          index: i,
                          child: ListTile(
                            contentPadding: const EdgeInsets.fromLTRB(20, 8, 4, 8),
                            title: Text(s.name, style: const TextStyle(fontSize: 20)),
                            subtitle: StopSubtitle(s.id, s.code),
                            onTap: () => setState(() {
                              if (!_expanded.remove(s.id)) _expanded.add(s.id);
                            }),
                            trailing: MoreButton([
                              (
                                label: t('Remove'),
                                destructive: true,
                                onTap: () => Favorites.instance.toggle(s.id, s.name, s.code),
                              ),
                            ]),
                          ),
                        ),
                        if (_expanded.contains(s.id) || (i == 0 && _expanded.isEmpty)) ...[
                          const Divider(indent: 20, endIndent: 20, height: 1),
                          if (Sources.owner(s.id) is StationSource)
                            StationStatus(
                              _stations.putIfAbsent(s.id, () => Api.station(s.id)),
                              key: ValueKey('${s.id}-$_refresh'),
                            )
                          else
                            FutureBuilder(
                              key: ValueKey('${s.id}-$_refresh'),
                              future: _data.putIfAbsent(s.id, () => loadStop(s.id)),
                              builder: (_, snap) => snap.hasData
                                  ? DepartureList(snap.data!.$1, snap.data!.$2)
                                  : Padding(
                                      padding: const EdgeInsets.all(20),
                                      child: snap.hasError
                                          ? Text(t('Could not load departures'))
                                          : const CircularProgressIndicator(),
                                    ),
                            ),
                        ],
                      ],
                    ),
                  ),
                ),
          ],
        );
      },
    ),
  );

  List<Widget> _searchResults() => [
    FutureBuilder(
      future: _results,
      builder: (context, snap) {
        if (!snap.hasData) {
          return Padding(
            padding: const EdgeInsets.all(24),
            child: Center(child: snap.hasError ? Text(t('Could not load stop')) : const CircularProgressIndicator()),
          );
        }
        final (allPlaces, allLines) = snap.data!;
        final (sources, source) = _sourcesIn([...allPlaces.map((s) => s.id), ...allLines.map((l) => l.id)]);
        bool shown(String id) => source == null || Sources.owner(id) == source;
        final places = allPlaces.where((s) => shown(s.id)), lines = allLines.where((l) => shown(l.id)).toList();
        final stops = places.whereType<Stop>().toList(), stations = places.whereType<BikeStation>().toList();
        if (places.isEmpty && lines.isEmpty) {
          return Padding(
            padding: const EdgeInsets.all(24),
            child: Center(child: Text(t('No results.'))),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SourceFilter(sources, source, _selectSource),
            if (lines.isNotEmpty) SectionHeader(t('Lines')),
            for (final l in lines.take(10))
              Material(
                color: Colors.white,
                child: ListTile(
                  leading: LineBadge(l.code, l.color, textColor: l.textColor),
                  title: Text(l.name),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => LineScreen(l))),
                ),
              ),
            if (stops.isNotEmpty) SectionHeader(t('Stops')),
            for (final s in stops)
              Material(
                color: Colors.white,
                child: ListTile(
                  leading: Icon(Icons.signpost_outlined, color: Sources.owner(s.id).color),
                  title: Text(s.name),
                  subtitle: StopSubtitle(s.id, s.code),
                  trailing: FavoriteStar(s.id, s.name, s.code),
                  onTap: () => showStopSheet(context, s),
                ),
              ),
            if (stations.isNotEmpty) SectionHeader(t('Bike stations')),
            for (final s in stations)
              Material(
                color: Colors.white,
                child: ListTile(
                  leading: Icon(Icons.directions_bike, color: Sources.owner(s.id).color),
                  title: Text(s.name),
                  subtitle: StopSubtitle(s.id, s.code),
                  trailing: FavoriteStar(s.id, s.name, s.code),
                  onTap: () => showStationSheet(context, s),
                ),
              ),
          ],
        );
      },
    ),
  ];
}
