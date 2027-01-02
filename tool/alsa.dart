import 'build_gtfs.dart';
import 'build_palbus.dart';

/// A line of a city in ALSA's national feed, which has every service of the company.
class AlsaLine {
  /// Clean code and name: the feed has "ALSA - Linea 1" and "L1 Armunia-Hospitales".
  final String code, name;

  /// Its route ids in the feed. Palencia has one per direction.
  final List<String> routes;

  /// Destinations of its return trips, for the lines whose two directions have the same
  /// direction_id in the feed. Empty = one direction only (circular lines). Null = as in the feed.
  final Set<String>? returnTo;

  /// Whether the feed may come without it.
  final bool optional;

  /// The one the operator gives it, if the feed has another. Its text is white.
  final String? color;

  const AlsaLine(this.code, this.name, this.routes, {this.returnTo, this.optional = false, this.color});
}

/// City networks by id prefix. Palencia's is used only when build_palbus.dart fails.
/// The metropolitan lines (M1, M2...) are not here: Buscyl has them.
const alsaCities = <String, ({String operator, List<AlsaLine> lines})>{
  'leon': (
    operator: 'ALESA',
    lines: [
      AlsaLine('1', 'Armunia - Hospitales', ['9651']),
      AlsaLine('2', 'Doctor Fleming - Santo Domingo', ['9652'], returnTo: {'Demetrio Monteserín'}),
      AlsaLine('3', 'Santo Domingo - Universidad', ['9653']),
      AlsaLine(
        '4',
        'Barrio Pinilla - Crucero - Universidad',
        ['9654'],
        returnTo: {'San José. 9', 'Santo Domingo. Alfonso V'},
      ),
      AlsaLine('5', 'Oteruelo - Santo Domingo', ['9655'], returnTo: {'Oteruelo (Nueva.17)'}),
      AlsaLine('6', 'Puente Castro - Hospitales', ['9656']),
      AlsaLine('7c', 'Estación de Autobuses - Hospitales - El Ejido', ['9657'], returnTo: {}),
      AlsaLine('8', 'Trobajo del Cerecedo - Santo Domingo', ['9658']),
      AlsaLine('9c', 'Hospitales - Estación de Autobuses - El Ejido', ['9659'], returnTo: {}),
      AlsaLine('10', 'Crucero - Hospital Monte San Isidro', ['9660'], returnTo: {'Av.Magdalena. 9'}),
      AlsaLine('11', 'Eras de Renueva - La Chantría', ['9661']),
      AlsaLine(
        '12',
        'Barrio Pinilla - Eras de Renueva - Universidad',
        ['9662'],
        returnTo: {'San Ignacio De Loyola. 8', 'Santo Domingo. Alfonso V'},
      ),
      AlsaLine('13', 'La Chantría - Área 17', ['9663']),
      // One trip a day for students.
      AlsaLine('534', 'Directo Universidad', ['5068'], optional: true),
    ],
  ),
  'palencia': (
    operator: 'PALBUS',
    lines: [
      AlsaLine('1', 'San Antonio - Campus', ['12661', '12681'], color: 'DE5433'),
      AlsaLine('2', 'Camino de la Miranda - Campus', ['12662', '12682'], color: '00632E'),
      AlsaLine('3', 'Hospital Río Carrión - San Telmo', ['12663', '12683'], color: '0C3183'),
      AlsaLine('4', 'Allende el Río - Polígono - Cementerio - Sector 8', ['12664', '12684'], color: 'F8B334'),
      AlsaLine('5', 'Cristo - Hospital Río Carrión', ['12665', '12685'], color: '97BF0D'),
    ],
  ),
};

/// The tables of [city] alone, ready for buildGtfs. Lines get their code as id.
Map<String, List<Row>> selectAlsa(Map<String, List<Row>> gtfs, String city) {
  final (:operator, :lines) = alsaCities[city] ?? (throw ArgumentError('Unknown ALSA city: $city'));
  final lineOf = {
    for (final l in lines)
      for (final route in l.routes) route: l,
  };

  final trips = [
    for (final t in gtfs['trips'] ?? const <Row>[])
      if (lineOf[t['route_id']] case final line?)
        {
          ...t,
          'route_id': line.code,
          'trip_headsign': _name(t['trip_headsign'] ?? ''),
          if (line.returnTo case final back?) 'direction_id': back.contains(t['trip_headsign']) ? '1' : '0',
        },
  ];
  // buildGtfs shows the commonest trip of each direction and, in a tie, the first one: the longest.
  final stopCount = <String?, int>{};
  for (final s in gtfs['stop_times'] ?? const <Row>[]) {
    stopCount.update(s['trip_id'], (n) => n + 1, ifAbsent: () => 1);
  }
  trips.sort((a, b) {
    final longest = (stopCount[b['trip_id']] ?? 0) - (stopCount[a['trip_id']] ?? 0);
    return longest != 0 ? longest : a['trip_id']!.compareTo(b['trip_id']!);
  });
  final found = {for (final t in gtfs['trips'] ?? const <Row>[]) t['route_id']};
  final missing = [
    for (final MapEntry(key: route, value: line) in lineOf.entries)
      if (!line.optional && !found.contains(route)) '${line.code} ($route)',
  ];
  if (missing.isNotEmpty) throw FormatException('The feed has no trips of $city lines ${missing.join(', ')}');

  final routes = <String, Row>{};
  for (final r in gtfs['routes'] ?? const <Row>[]) {
    final line = lineOf[r['route_id']];
    if (line == null) continue;
    routes[line.code] ??= {
      ...r,
      'route_id': line.code,
      'route_short_name': line.code,
      'route_long_name': line.name,
      if (line.color case final color?) ...{'route_color': color, 'route_text_color': 'FFFFFF'},
    };
  }

  final tripIds = {for (final t in trips) t['trip_id']}, services = {for (final t in trips) t['service_id']};
  List<Row> ofServices(String table) => [
    for (final r in gtfs[table] ?? const <Row>[])
      if (services.contains(r['service_id'])) r,
  ];
  return {
    'agency': [
      for (final a in gtfs['agency'] ?? const <Row>[]) {...a, 'agency_name': operator},
    ],
    'routes': [for (final l in lines) ?routes[l.code]],
    'trips': trips,
    'stop_times': [
      for (final s in gtfs['stop_times'] ?? const <Row>[])
        if (tripIds.contains(s['trip_id'])) s,
    ],
    'stops': [
      for (final s in gtfs['stops'] ?? const <Row>[])
        {
          ...s,
          'stop_name': _name(s['stop_name'] ?? ''),
          // Its live times are asked for by this number.
          if (city == 'palencia') 'stop_code': palbusRef(s['stop_id'] ?? '') ?? '',
        },
    ],
    'calendar': ofServices('calendar'),
    'calendar_dates': ofServices('calendar_dates'),
  };
}

/// Palencia's stops end in "-P": "Av. Asturias -P".
String _name(String s) => s.replaceFirst(RegExp(r'\s*-P$'), '');
