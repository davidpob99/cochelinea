import 'package:material_ui/material_ui.dart';

import 'catalog.dart';

enum TransportMode { bus, train, bike }

Color hexColor(String? hex, [Color fallback = const Color(0xFF1F4E9C)]) =>
    hex == null || hex.length != 6 ? fallback : Color(int.parse('FF$hex', radix: 16));

/// "#RRGGBB", as map styles want it.
String cssColor(Color c) => '#${c.toARGB32().toRadixString(16).substring(2)}';

class Line {
  final String id, code, name;
  final String? operatorId;
  final Color color, textColor;
  final Map json;
  Line(this.json)
    : id = json['id'],
      code = json['code'] ?? '',
      name = json['name'] ?? '',
      operatorId = json['operator_id'],
      color = hexColor(json['color']),
      textColor = hexColor(json['text_color'], Colors.white);

  bool get suspended => name.contains('(SUSP)');
}

/// Sorts line codes as people do: 2, 10, 10A, C1, P2, P13.
int compareCodes(String a, String b) {
  final pattern = RegExp(r'^(\D*)(\d*)(.*)$');
  final x = pattern.firstMatch(a)!, y = pattern.firstMatch(b)!;
  final prefix = x[1]!.compareTo(y[1]!);
  if (prefix != 0) return prefix;
  final number = (int.tryParse(x[2]!) ?? -1).compareTo(int.tryParse(y[2]!) ?? -1);
  return number != 0 ? number : x[3]!.compareTo(y[3]!);
}

class Operator {
  final String id, name;

  /// Business group and contact details; only Buscyl gives them.
  final String? group, phone, url, bookingUrl;
  Operator(Map j)
    : id = j['id'],
      name = j['company'] ?? j['name'] ?? j['id'],
      group = j['group'],
      phone = j['phone'],
      url = j['url'],
      bookingUrl = j['booking_url'];
}

class BusRoute {
  final String id, name;
  final String? headsign;

  /// How many stops it has, if known.
  final int? stopCount;
  BusRoute(Map j, {this.stopCount}) : id = j['id'], name = j['name'] ?? j['headsign'] ?? '', headsign = j['headsign'];
}

/// A way a line runs, with the routes that go that way: the main one first.
class Direction {
  final String name;
  final List<BusRoute> routes;
  const Direction(this.name, this.routes);
}

/// Trips of every route of a direction on one day, by departure time.
typedef DirectionTrips = ({bool published, List<(BusRoute, Trip)> trips});

/// Something a source puts on the map.
sealed class Place {
  final String id, name;
  final double lat, lon;
  const Place({required this.id, required this.name, required this.lat, required this.lon});
}

class Stop extends Place {
  final String? code;
  Stop(Map j)
    : code = j['code'],
      super(
        id: j['id'],
        name: j['name'] ?? '',
        lat: (j['lat'] as num?)?.toDouble() ?? 0,
        lon: (j['lon'] as num?)?.toDouble() ?? 0,
      );
}

/// A station of public bikes, as it is now.
class BikeStation extends Place {
  final String? code;

  /// Bikes ready to be taken, and free docks.
  final int mechanical, electric, docks;

  /// Whether bikes can be taken and returned.
  final bool renting, returning;
  const BikeStation({
    required super.id,
    required super.name,
    required super.lat,
    required super.lon,
    this.code,
    required this.mechanical,
    required this.electric,
    required this.docks,
    this.renting = true,
    this.returning = true,
  });
}

class Departure {
  final String? routeId, lineId, lineCode, headsign;
  final DateTime time;
  final bool live;
  Departure({this.routeId, this.lineId, this.lineCode, this.headsign, required this.time, this.live = false});

  factory Departure.ofRoute(Catalog c, String? routeId, DateTime time, {bool live = false}) {
    final route = c.routeById[routeId];
    return Departure(
      routeId: routeId,
      lineId: route?['line_id'],
      lineCode: c.lineById[route?['line_id']]?['code'],
      headsign: route?['headsign'] ?? route?['name'],
      time: time,
      live: live,
    );
  }

  int get minutes => time.difference(DateTime.now()).inMinutes.clamp(0, 9999);

  String get label {
    if (minutes < 60) return '$minutes min';
    return hhmm(time);
  }
}

/// The next departure of a line from a stop, on a later day. When [skipped], some day before
/// it has no timetable yet: there could be one sooner.
typedef LaterDeparture = ({Departure departure, bool skipped});

String _two(int n) => n.toString().padLeft(2, '0');

/// Local wall-clock time.
String hhmm(DateTime time) {
  final t = time.toLocal();
  return '${_two(t.hour)}:${_two(t.minute)}';
}

String isoDate(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';

/// By date, since the days when the clocks change do not last 24 hours.
DateTime nextDay(DateTime d, [int days = 1]) => DateTime(d.year, d.month, d.day + days);

class Trip {
  final String id;
  final DateTime departure;
  final DateTime? arrival;
  const Trip({required this.id, required this.departure, this.arrival});
}

Trip earliest(List<Trip> trips) => trips.reduce((a, b) => b.departure.isBefore(a.departure) ? b : a);

/// Trips of a route on one day, by departure time.
class DayTrips {
  /// False when the source has no timetable for that day yet, as opposed to no service.
  final bool published;
  final List<Trip> trips;
  const DayTrips(this.trips, {this.published = true});
}

/// The next day a route runs after a given one.
class NextService {
  /// Day of the timetable and its first trip, or null if there is none up to [until].
  final (DateTime, Trip)? found;

  /// Last day looked at that has a timetable.
  final DateTime until;

  /// Whether some day before it has no timetable yet: there could be service sooner.
  final bool skipped;
  const NextService({this.found, required this.until, this.skipped = false});
}

/// A service change affecting some lines or stops.
class Alert {
  final String title;
  final String? description;
  final Set<String> lineIds, stopIds;
  final bool suspended;
  const Alert({
    required this.title,
    this.description,
    this.lineIds = const {},
    this.stopIds = const {},
    this.suspended = false,
  });
}
