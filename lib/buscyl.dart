import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

const _base = 'https://www.buscyl.es/mobileappgatewayserviceapi/api';
const _lang = {'language': 'es'};

class BuscylException implements Exception {
  final int status;
  const BuscylException(this.status);
  @override
  String toString() => 'Buscyl HTTP $status';
}

class Buscyl {
  /// For tool/build_buscyl.dart, which makes thousands of requests: called before each one,
  /// it can delay it or, by throwing, prevent it.
  static Future<void> Function()? beforeRequest;
  static final headers = {'Accept': 'application/json'};
  static final retriedStatus = {429, 500, 502, 503, 504};

  static final _client = http.Client();
  static var _active = 0;
  static final _queue = <Completer<void>>[];

  static Future<dynamic> _get(String path, [Map<String, String>? params]) async {
    if (_active >= 4) {
      final c = Completer<void>();
      _queue.add(c);
      await c.future;
    }
    _active++;
    try {
      return await _fetch(path, params);
    } finally {
      _active--;
      if (_queue.isNotEmpty) _queue.removeAt(0).complete();
    }
  }

  static Future<dynamic> _fetch(String path, Map<String, String>? params) async {
    final uri = Uri.parse('$_base/$path').replace(queryParameters: params);
    for (var attempt = 0; ; attempt++) {
      await beforeRequest?.call();
      final res = await _client.get(uri, headers: headers).timeout(const Duration(seconds: 60));
      if (res.statusCode < 400) return jsonDecode(utf8.decode(res.bodyBytes));
      if (attempt > 0 || !retriedStatus.contains(res.statusCode)) {
        throw BuscylException(res.statusCode);
      }
      await Future.delayed(const Duration(seconds: 2));
    }
  }

  static Future<Map> version() async => await _get('topology/version/');
  static Future<List> operators() async => await _get('cartography/operators');
  static Future<List> provinces() async => await _get('cartography/provinces', _lang);
  static Future<List> municipalities() async => await _get('cartography/municipalities', _lang);
  static Future<List> lines() async => await _get('topology/lines/', _lang);
  static Future<List> routes() async => await _get('topology/routes/', _lang);
  static Future<List> stops() async => await _get('topology/stops/', _lang);
  static Future<List> routeStops() async => await _get('topology/routestops/', _lang);

  static Future<List> routeCoordinates(String routeId) async =>
      await _get('cartography/routeCoordinates', {'routeAppId': routeId});

  static Future<List> estimations(String stopId) async => await _get('estimations/', {'routePointAppId': stopId});

  static Future<List> trips(String operatorId, String routeId, String date) async => [
    for (final t in await _get('timetable/trips', {
      'organizationAppId': operatorId,
      'routeAppId': routeId,
      'date': date,
    }))
      if (t['iIdLineaTrayecto'] == routeId) t,
  ];

  static Future<List> passingTimes(String operatorId, String tripId, String date) async => await _get(
    'timetable/theoreticalarrivaltimes',
    {'organizationAppId': operatorId, 'date': date, 'serviceJourneyAppId': tripId},
  );
}
