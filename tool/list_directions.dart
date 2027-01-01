// Lists the directions deduced for the Buscyl lines, to review lib/directions.dart: each route
// with its group, "*" if it is a main one, its headsign, and its first and last stops.
//
// dart run tool/list_directions.dart [line code]    (without a code, those with over two routes)
import 'dart:io';

import 'package:cochelinea/buscyl.dart';
import 'package:cochelinea/directions.dart';

Future<void> main(List<String> args) async {
  final (lines, routes, stops, routeStops) = await (
    Buscyl.lines(),
    Buscyl.routes(),
    Buscyl.stops(),
    Buscyl.routeStops(),
  ).wait;
  final stopById = <String, Map>{
    for (final s in stops)
      if (s['dLat'] != null && s['dLong'] != null)
        s['iIdParada']: {'name': s['sDenominacion'], 'lat': s['dLat'], 'lon': s['dLong']},
  };
  routeStops.sort((a, b) => (a['iOrdenEnTrayecto'] as num).compareTo(b['iOrdenEnTrayecto'] as num));
  final stopsByRoute = <String, List<String>>{};
  for (final s in routeStops) {
    stopsByRoute.putIfAbsent(s['iIdTrayecto'], () => []).add(s['iIdParada']);
  }
  // In the order of Catalog.
  routes.sort((a, b) {
    if (a['bPrincipal'] != b['bPrincipal']) return a['bPrincipal'] == true ? -1 : 1;
    return (a['sIdPublico'] ?? '').compareTo(b['sIdPublico'] ?? '');
  });
  final routesByLine = <String, List<Map>>{};
  for (final r in routes) {
    routesByLine.putIfAbsent(r['iIdLinea'], () => []).add({
      'id': r['iIdLineaTrayecto'],
      'name': (r['sDenominacion'] ?? '').trim(),
      'headsign': r['sTextoPI'],
      'is_main': r['bPrincipal'] == true,
    });
  }

  final counts = <int, int>{};
  for (final l in lines) {
    final own = routesByLine[l['iIdLinea']] ?? const <Map>[];
    if (args.isEmpty ? own.length <= 2 : l['sCodigoPublico'] != args.first) continue;
    final groups = groupRoutes(own, stopsByRoute: stopsByRoute, stopById: stopById);
    final names = directionNames(l['sDenominacion'] ?? '', groups);
    counts.update(groups.length, (n) => n + 1, ifAbsent: () => 1);
    stdout.writeln('${l['sCodigoPublico']} ${l['sDenominacion']}');
    for (final (i, group) in groups.indexed) {
      stdout.writeln('  ${i + 1}. ${names[i]}');
      for (final r in group) {
        final way = [for (final id in stopsByRoute[r['id']] ?? const <String>[]) ?stopById[id]?['name']];
        stdout.writeln(
          '     ${r['is_main'] ? '*' : ' '} ${r['name']} | ${r['headsign'] ?? ''} | ${way.length} | '
          '${way.firstOrNull} > ${way.lastOrNull}',
        );
      }
    }
  }
  final sorted = counts.keys.toList()..sort();
  stdout.writeln([for (final n in sorted) '$n directions: ${counts[n]} lines'].join(', '));
  exit(0); // The HTTP client keeps connections open.
}
