import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../location.dart';
import '../models.dart';
import '../station_icon.dart';
import '../widgets.dart';
import 'itinerary_screen.dart';
import 'place_picker.dart';
import 'planner.dart';
import 'saved_places.dart';
import 'timetables.dart';

class _NoLocation implements Exception {
  const _NoLocation();
}

/// "Cómo llegar": where from, where to and when, and the ways to go.
class PlannerScreen extends StatefulWidget {
  final PlannerPlace? from, to;

  /// Replaceable in tests.
  final Future<Journeys> Function(Point from, Point to, DateTime when, {bool bikes}) plan;
  const PlannerScreen({super.key, this.from, this.to, this.plan = planJourney});

  @override
  State<PlannerScreen> createState() => _PlannerScreenState();
}

class _PlannerScreenState extends State<PlannerScreen> {
  late PlannerPlace? _from = widget.from ?? PlannerPlace.here, _to = widget.to;
  DateTime? _when; // null = now
  Future<Journeys>? _journeys;

  @override
  void initState() {
    super.initState();
    _search();
  }

  void _search() {
    final from = _from, to = _to;
    _journeys = from == null || to == null ? null : _plan(from, to);
  }

  Future<Journeys> _plan(PlannerPlace from, PlannerPlace to) async {
    Point? here;
    if (from.point == null || to.point == null) {
      final position = await currentPosition().catchError((Object e) {
        debugPrint('locate: $e');
        return null;
      });
      if (position == null) throw const _NoLocation();
      here = (lat: position.latitude, lon: position.longitude);
    }
    return widget.plan(
      from.point ?? here!,
      to.point ?? here!,
      _when ?? DateTime.now(),
      bikes: PlannerPrefs.instance.bikes,
    );
  }

  Future<void> _pick({required bool origin}) async {
    final place = await Navigator.push(
      context,
      MaterialPageRoute<PlannerPlace>(builder: (_) => PlacePicker(t(origin ? 'From' : 'Destination'))),
    );
    if (place == null || !mounted) return;
    setState(() {
      origin ? _from = place : _to = place;
      _search();
    });
  }

  void _swap() => setState(() {
    final from = _from;
    _from = _to;
    _to = from;
    _search();
  });

  Future<void> _pickTime() async {
    final now = DateTime.now(), today = DateUtils.dateOnly(now), chosen = _when ?? now;
    final day = await showDatePicker(
      context: context,
      initialDate: chosen.isBefore(today) ? today : chosen,
      firstDate: today,
      lastDate: today.add(const Duration(days: 90)),
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(chosen));
    if (time == null || !mounted) return;
    setState(() {
      _when = DateTime(day.year, day.month, day.day, time.hour, time.minute);
      _search();
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.white,
      centerTitle: true,
      title: Text(t('Directions')),
    ),
    body: ListView(
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 40),
      children: [
        Material(
          color: Colors.white,
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      children: [
                        _end(Icons.trip_origin, t('From'), _from, () => _pick(origin: true)),
                        const Divider(height: 1, indent: 56),
                        _end(Icons.location_pin, t('Destination'), _to, () => _pick(origin: false)),
                      ],
                    ),
                  ),
                  IconButton(icon: const Icon(Icons.swap_vert), tooltip: t('Swap'), onPressed: _swap),
                  const SizedBox(width: 8),
                ],
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.schedule),
                title: Text(
                  _when == null
                      ? t('Leave now')
                      : '${MaterialLocalizations.of(context).formatMediumDate(_when!)}, ${hhmm(_when!)}',
                ),
                trailing: _when == null
                    ? const Icon(Icons.arrow_drop_down)
                    : IconButton(
                        icon: const Icon(Icons.close),
                        tooltip: t('Leave now'),
                        onPressed: () => setState(() {
                          _when = null;
                          _search();
                        }),
                      ),
                onTap: _pickTime,
              ),
              const Divider(height: 1),
              SwitchListTile.adaptive(
                secondary: const Icon(Icons.directions_bike),
                title: Text(t('Bike')),
                value: PlannerPrefs.instance.bikes,
                activeTrackColor: accent,
                onChanged: (on) => setState(() {
                  PlannerPrefs.instance.bikes = on;
                  _search();
                }),
              ),
            ],
          ),
        ),
        if (_to == null)
          ListenableBuilder(
            listenable: PlannerPrefs.instance,
            builder: (_, _) => Padding(
              padding: const EdgeInsets.all(16),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final p in PlannerPrefs.instance.places)
                    ActionChip(
                      avatar: Icon(p.kind.icon, color: accent),
                      label: Text(p.name),
                      backgroundColor: Colors.white,
                      onPressed: () => setState(() {
                        _to = PlannerPlace(p.name, p.point);
                        _search();
                      }),
                    ),
                ],
              ),
            ),
          ),
        if (_journeys != null) FutureBuilder(future: _journeys, builder: (_, snap) => _results(snap)),
      ],
    ),
  );

  Widget _end(IconData icon, String label, PlannerPlace? place, VoidCallback onTap) => ListTile(
    leading: Icon(icon, color: accent),
    title: Text(label, style: const TextStyle(fontSize: 13, color: Colors.black54)),
    subtitle: Text(
      place?.name ?? t('Choose a place'),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 17, color: place == null ? Colors.black45 : Colors.black87),
    ),
    onTap: onTap,
  );

  Widget _message(String text) => Padding(
    padding: const EdgeInsets.all(32),
    child: Text(text, textAlign: TextAlign.center),
  );

  Widget _results(AsyncSnapshot<Journeys> snap) {
    if (snap.connectionState != ConnectionState.done) {
      return Padding(
        padding: const EdgeInsets.all(32),
        child: Column(spacing: 16, children: [const CircularProgressIndicator(), Text(t('Looking for routes…'))]),
      );
    }
    if (snap.hasError) {
      debugPrint('plan: ${snap.error}');
      return _message(
        t(switch (snap.error) {
          NoTimetable() => 'Timetable not published yet',
          _NoLocation() => 'Your location is not available. Choose another place.',
          _ => 'Could not load timetable',
        }),
      );
    }
    final journeys = snap.data!;
    final rides = journeys.itineraries.any((i) => i.rides.isNotEmpty);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (journeys.missing.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: Text('${t('Without timetable for that day:')} ${journeys.missing.join(', ')}'),
          ),
        if (journeys.itineraries.isNotEmpty) SectionHeader(t('Routes')),
        for (final i in journeys.itineraries)
          Padding(padding: const EdgeInsets.only(bottom: 12), child: _ItineraryTile(i, journeys)),
        if (!rides)
          SizedBox(
            width: double.infinity,
            child: _message(
              t(
                !journeys.stopsNearFrom
                    ? 'There are no stops near the origin.'
                    : !journeys.stopsNearTo
                    ? 'There are no stops near the destination.'
                    : 'No bus routes found.',
              ),
            ),
          )
        else
          _message(t('Scheduled times, without delays. Walks and bike rides are estimated in a straight line.')),
      ],
    );
  }
}

String formatDuration(Duration d) {
  final minutes = (d.inSeconds / 60).round();
  return minutes < 60 ? '$minutes min' : '${minutes ~/ 60} h ${minutes % 60} min';
}

/// "850 m", "1,4 km".
String formatDistance(int metres) {
  if (metres < 1000) return '$metres m';
  final km = (metres / 1000).toStringAsFixed(1);
  return '${lang.value == 'es' ? km.replaceAll('.', ',') : km} km';
}

class _ItineraryTile extends StatelessWidget {
  final Itinerary itinerary;
  final Journeys journeys;
  const _ItineraryTile(this.itinerary, this.journeys);

  @override
  Widget build(BuildContext context) {
    final i = itinerary;
    const grey = TextStyle(color: Colors.black54, fontSize: 15);
    // A search late at night can lead to the next morning.
    final otherDay = !DateUtils.isSameDay(i.start.toLocal(), DateTime.now());
    return Material(
      color: Colors.white,
      child: InkWell(
        onTap: () =>
            Navigator.push(context, MaterialPageRoute<void>(builder: (_) => ItineraryScreen(itinerary, journeys))),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              if (otherDay) Text(MaterialLocalizations.of(context).formatMediumDate(i.start.toLocal()), style: grey),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${hhmm(i.start)} → ${hhmm(i.end)}',
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
                    ),
                  ),
                  Text(formatDuration(i.duration), style: const TextStyle(fontSize: 17)),
                ],
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final (n, leg) in i.legs.indexed) ...[
                    if (n > 0) const Icon(Icons.chevron_right, size: 18, color: Colors.black38),
                    switch (leg) {
                      WalkLeg() => Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.directions_walk, size: 20, color: Colors.black54),
                          Text(formatDuration(leg.end.difference(leg.start)), style: grey),
                        ],
                      ),
                      BikeLeg() => Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.directions_bike, size: 20, color: mechanicalBikeColor),
                          const SizedBox(width: 2),
                          Text(formatDuration(leg.end.difference(leg.start)), style: grey),
                        ],
                      ),
                      RideLeg() => _badge(journeys.lines[leg.routeId]),
                    },
                  ],
                ],
              ),
              if (i.rides.isNotEmpty)
                Text(switch (i.changes) {
                  0 => t('Direct'),
                  1 => t('1 change'),
                  final n => '$n ${t('changes')}',
                }, style: grey),
            ],
          ),
        ),
      ),
    );
  }

  Widget _badge(Line? line) => line == null
      ? const Icon(Icons.directions_bus)
      : LineBadge(line.code, line.color, textColor: line.textColor, size: 36);
}
