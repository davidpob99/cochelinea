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

  Future<void> _pickDay() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final day = await showDatePicker(
      context: context,
      initialDate: _day.isBefore(today) ? today : _day,
      firstDate: today,
      lastDate: DateTime(today.year + 1, today.month, today.day),
    );
    if (day == null || !mounted) return;
    setState(() {
      _day = day;
      _trips = Api.trips(widget.route.id, day);
    });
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
            return Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                t(snap.data!.published ? 'No service on this day' : 'Timetable not published yet'),
                textAlign: TextAlign.center,
              ),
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
