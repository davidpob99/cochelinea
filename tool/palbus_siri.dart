// Gives each built Palencia stop the SIRI reference PALBUS knows it by, so the app can ask
// GetStopMonitoring for it (see lib/sources/palencia_source.dart). ALSA's feed, which holds the
// timetable, carries no such code.
//
// StopPointsDiscovery answers with one AnnotatedStopPointRef per stop: its StopPointRef, name and
// coordinates. ALSA's and PALBUS' coordinates for the same stop differ by a few metres, so each
// stop is matched to the nearest SIRI one (no pair is farther than ~130 m).
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';

import 'build_gtfs.dart';

// palbus.es is behind a WAF (Imperva/Incapsula) that only lets the app's user agent through.
const _siriUrl = 'https://www.palbus.es/Siri/SiriWS.asmx';
const _userAgent = 'ksoap2-android/2.6.0+';

typedef _SiriStop = ({String ref, String name, double lat, double lon});

/// Writes each stop's SIRI reference into its `code` and refreshes the version over the new data.
/// Best effort: if PALBUS cannot be reached, the timetable is still published, without live refs.
Future<void> addPalbusCodes(Output result) async {
  final stops = (result.data['stops'] as List).cast<Map>();
  final Map<String, String> codes;
  try {
    codes = await palbusStopCodes(stops);
  } catch (e) {
    stderr.writeln('PALBUS SIRI: could not read the live references ($e); publishing without them');
    return;
  }
  var matched = 0;
  for (final s in stops) {
    if (codes[s['id']] case final ref?) {
      s['code'] = ref;
      matched++;
    }
  }
  stderr.writeln('PALBUS SIRI: matched $matched/${stops.length} stops to a live reference');
  // The codes are part of what the app downloads, so the version must change with them. Same
  // formula as buildGtfs, over the data without the version it had computed.
  result.data.remove('version');
  result.data['version'] = sha1.convert(utf8.encode(jsonEncode([result.data, result.shapes]))).toString().substring(
    0,
    12,
  );
}

/// The SIRI reference of each stop, by its built id. Stops with none near are left out.
Future<Map<String, String>> palbusStopCodes(List<Map> stops) async {
  if (stops.isEmpty) return const {};
  final lats = [for (final s in stops) (s['lat'] as num).toDouble()];
  final lons = [for (final s in stops) (s['lon'] as num).toDouble()];
  final siri = await _discover(
    minLat: lats.reduce(min) - 0.02,
    maxLat: lats.reduce(max) + 0.02,
    minLon: lons.reduce(min) - 0.02,
    maxLon: lons.reduce(max) + 0.02,
  );
  if (siri.isEmpty) throw const FormatException('PALBUS returned no stops');

  final codes = <String, String>{};
  for (final s in stops) {
    final lat = (s['lat'] as num).toDouble(), lon = (s['lon'] as num).toDouble();
    _SiriStop? best;
    var bestMetres = double.infinity;
    for (final sp in siri) {
      final d = _metres(lat, lon, sp.lat, sp.lon);
      if (d < bestMetres) {
        bestMetres = d;
        best = sp;
      }
    }
    if (best == null) continue;
    // Beyond that it is not the same stop; name it so the maintainer can check a doubtful match.
    if (bestMetres > 250) continue;
    if (bestMetres > 80) stderr.writeln('PALBUS SIRI: "${s['name']}" matched ${best.ref} "${best.name}" at '
        '${bestMetres.round()} m');
    codes[s['id'] as String] = best.ref;
  }
  return codes;
}

Future<List<_SiriStop>> _discover({
  required double minLat,
  required double maxLat,
  required double minLon,
  required double maxLon,
}) async {
  final body =
      '<?xml version="1.0" encoding="UTF-8"?>'
      '<soap:Envelope xmlns:soap="http://schemas.xmlsoap.org/soap/envelope/"><soap:Body>'
      '<StopPointsDiscovery xmlns="http://tempuri.org/"><request>'
      '<Request xmlns="" xmlns:s="http://www.siri.org.uk/siri" version="2.0">'
      '<s:RequestTimestamp>${DateTime.now().toUtc().toIso8601String()}</s:RequestTimestamp>'
      '<s:AccountId>siripalbus</s:AccountId><s:AccountKey>siri1palbus*</s:AccountKey>'
      '<s:RequestorRef>cochelinea</s:RequestorRef>'
      '<s:BoundingBox>'
      '<s:UpperLeft><s:Latitude>$maxLat</s:Latitude><s:Longitude>$minLon</s:Longitude></s:UpperLeft>'
      '<s:LowerRight><s:Latitude>$minLat</s:Latitude><s:Longitude>$maxLon</s:Longitude></s:LowerRight>'
      '</s:BoundingBox>'
      '<s:StopPointsDetailLevel>full</s:StopPointsDetailLevel>'
      '</Request></request></StopPointsDiscovery></soap:Body></soap:Envelope>';
  final xml = await _post(body, 'StopPointsDiscovery');
  final out = <_SiriStop>[];
  final stops = RegExp(r'<AnnotatedStopPointRef\b[^>]*>(.*?)</AnnotatedStopPointRef>', dotAll: true);
  for (final m in stops.allMatches(xml)) {
    final b = m[1]!;
    final ref = _tag(b, 'StopPointRef');
    final lat = double.tryParse(_tag(b, 'Latitude') ?? '');
    final lon = double.tryParse(_tag(b, 'Longitude') ?? '');
    if (ref == null || lat == null || lon == null) continue;
    out.add((ref: ref, name: _tag(b, 'StopName') ?? '', lat: lat, lon: lon));
  }
  return out;
}

Future<String> _post(String body, String action) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 30);
  try {
    final req = await client.postUrl(Uri.parse(_siriUrl));
    req.headers.set(HttpHeaders.userAgentHeader, _userAgent);
    req.headers.set(HttpHeaders.contentTypeHeader, 'text/xml; charset=utf-8');
    req.headers.set('SOAPAction', '"http://tempuri.org/$action"');
    req.add(utf8.encode(body));
    final res = await req.close().timeout(const Duration(seconds: 30));
    final text = await res.transform(utf8.decoder).join();
    if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode} from PALBUS');
    return text;
  } finally {
    client.close(force: true);
  }
}

String? _tag(String xml, String tag) =>
    RegExp('<$tag\\b[^>]*>(.*?)</$tag>', dotAll: true).firstMatch(xml)?[1]?.trim();

/// Metres between two points (haversine).
double _metres(double lat1, double lon1, double lat2, double lon2) {
  const r = 6371000.0, rad = pi / 180;
  final dLat = (lat2 - lat1) * rad, dLon = (lon2 - lon1) * rad;
  final h = pow(sin(dLat / 2), 2) + cos(lat1 * rad) * cos(lat2 * rad) * pow(sin(dLon / 2), 2);
  return 2 * r * asin(min(1.0, sqrt(h)));
}
