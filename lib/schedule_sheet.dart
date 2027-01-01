import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'i18n.dart';

/// Trips of a route on a chosen day; tapping one shows its time at each stop.
void showScheduleSheet(BuildContext context, BusRoute route) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  backgroundColor: Colors.white,
  builder: (_) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: 0.6,
    maxChildSize: 0.9,
    builder: (_, scroll) => _ScheduleSheet(route, scroll),
  ),
);

class _ScheduleSheet extends StatefulWidget {
  final BusRoute route;
  final ScrollController scroll;
  const _ScheduleSheet(this.route, this.scroll);

  @override
  State<_ScheduleSheet> createState() => _ScheduleSheetState();
}

class _ScheduleSheetState extends State<_ScheduleSheet> {
  DateTime _day = DateUtils.dateOnly(DateTime.now());
  late Future<DayTrips> _trips = Api.trips(widget.route.id, _day);

  /// Last day that can be chosen.
  static DateTime _lastDay() {
    final today = DateTime.now();
    return DateTime(today.year + 1, today.month, today.day);
  }

  void _show(DateTime day) => setState(() {
    _day = day;
    _trips = Api.trips(widget.route.id, day);
  });

  Future<void> _pickDay() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final day = await showDatePicker(
      context: context,
      initialDate: _day.isBefore(today) ? today : _day,
      firstDate: today,
      lastDate: _lastDay(),
    );
    if (day == null || !mounted) return;
    _show(day);
  }

  @override
  Widget build(BuildContext context) => ListView(
    controller: widget.scroll,
    padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 20),
    children: [
      ListTile(
        title: Text(t('Timetable'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
        subtitle: Text(widget.route.name),
      ),
      ListTile(
        leading: const Icon(Icons.calendar_today_outlined),
        title: Text(MaterialLocalizations.of(context).formatFullDate(_day)),
        trailing: const Icon(Icons.arrow_drop_down),
        onTap: _pickDay,
      ),
      const Divider(height: 1),
      FutureBuilder(
        key: ValueKey(_day),
        future: _trips,
        builder: (_, snap) {
          if (!snap.hasData) return _Pending(failed: snap.hasError);
          if (snap.data!.trips.isEmpty) {
            final published = snap.data!.published;
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    t(published ? 'No service on this day' : 'Timetable not published yet'),
                    textAlign: TextAlign.center,
                  ),
                ),
                if (published) _NextService(widget.route.id, _day, _lastDay(), onTap: _show),
              ],
            );
          }
          return Column(
            children: [
              for (final trip in snap.data!.trips)
                ExpansionTile(
                  key: ValueKey(trip.id),
                  shape: const Border(),
                  title: Text(
                    [trip.departure, ?trip.arrival].map(hhmm).join(' → '),
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  children: [_StopTimes(widget.route.id, trip, _day)],
                ),
            ],
          );
        },
      ),
    ],
  );
}

/// The next departure after a day without service; tapping it shows its day.
class _NextService extends StatefulWidget {
  final String routeId;
  final DateTime after, last;
  final ValueChanged<DateTime> onTap;
  const _NextService(this.routeId, this.after, this.last, {required this.onTap});

  @override
  State<_NextService> createState() => _NextServiceState();
}

class _NextServiceState extends State<_NextService> {
  late final _next = Api.nextService(widget.routeId, widget.after, widget.last);

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _next,
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) return const _Pending(failed: false);
      final next = snap.data;
      // After a failure nothing is known about the other days.
      if (next == null) return const SizedBox();
      final format = MaterialLocalizations.of(context).formatFullDate;
      if (next.found case (final day, final trip)) {
        // The trips after midnight leave the day after the one of their timetable.
        final time = trip.departure.toLocal();
        return ListTile(
          leading: const Icon(Icons.event_available_outlined),
          title: Text(t(next.skipped ? 'Next published departure' : 'Next departure')),
          subtitle: Text('${format(time)}, ${hhmm(time)}'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => widget.onTap(day),
        );
      }
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Text('${t('No departures published until')} ${format(next.until)}', textAlign: TextAlign.center),
      );
    },
  );
}

class _StopTimes extends StatefulWidget {
  final String routeId;
  final Trip trip;
  final DateTime day;
  const _StopTimes(this.routeId, this.trip, this.day);

  @override
  State<_StopTimes> createState() => _StopTimesState();
}

class _StopTimesState extends State<_StopTimes> {
  late final _times = Api.stopTimes(widget.routeId, widget.trip, widget.day);

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _times,
    builder: (_, snap) => !snap.hasData
        ? _Pending(failed: snap.hasError)
        : Column(
            children: [
              for (final (stop, time) in snap.data!)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 64,
                        child: Text(hhmm(time), style: const TextStyle(fontWeight: FontWeight.w600)),
                      ),
                      Expanded(child: Text(stop.name)),
                    ],
                  ),
                ),
            ],
          ),
  );
}

class _Pending extends StatelessWidget {
  final bool failed;
  const _Pending({required this.failed});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(20),
    child: Center(child: failed ? Text(t('Could not load timetable')) : const CircularProgressIndicator()),
  );
}
