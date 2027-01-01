import 'dart:convert';
import 'dart:typed_data';

import 'package:cochelinea/models.dart';
import 'package:cochelinea/sources/gtfs_realtime.dart';
import 'package:cochelinea/sources/gtfs_schedule.dart';
import 'package:cochelinea/sources/renfe_source.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/build_renfe.dart';
import 'build_renfe_test.dart' show cercanias, longDistance, provinces;

/// Fields of a protobuf message: numbers, texts and messages.
List<int> message(List<(int, Object)> fields) {
  List<int> varint(int v) {
    final out = <int>[];
    var rest = BigInt.from(v).toUnsigned(64);
    do {
      final low = (rest & BigInt.from(0x7F)).toInt();
      rest >>= 7;
      out.add(rest == BigInt.zero ? low : low | 0x80);
    } while (rest != BigInt.zero);
    return out;
  }

  return [
    for (final (field, value) in fields)
      ...switch (value) {
        final int v => [...varint(field << 3), ...varint(v)],
        final String s => [...varint(field << 3 | 2), ...varint(utf8.encode(s).length), ...utf8.encode(s)],
        final List<int> m => [...varint(field << 3 | 2), ...varint(m.length), ...m],
        _ => throw ArgumentError(value),
      },
  ];
}

void main() {
  final catalog = GtfsCatalog(jsonDecode(jsonEncode(buildRenfe(cercanias, longDistance, provinces).data)));
  // 11 Jan 2027, 08:05 in Madrid (UTC+1).
  final now = DateTime.utc(2027, 1, 11, 7, 5);
  int unix(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;

  /// As Renfe sends it: the next stop by id, without its sequence nor the date of the trip.
  Uint8List feed(
    String trip, {
    String? stop,
    int? delay,
    DateTime? time,
    bool cancelled = false,
    bool skipped = false,
    String? date,
  }) => Uint8List.fromList(
    message([
      (1, message([(3, unix(now))])),
      (
        2,
        message([
          (1, 'x'),
          (
            3,
            message([
              (1, message([(1, trip), if (date != null) (3, date), (4, cancelled ? 3 : 0)])),
              if (stop != null)
                (
                  2,
                  message([
                    (4, stop),
                    if (skipped) (5, 1),
                    if (!skipped) (2, message([if (delay != null) (1, delay), if (time != null) (2, unix(time))])),
                  ]),
                ),
            ]),
          ),
        ]),
      ),
    ]),
  );
  List<(String, bool)> departures(String stop, [Uint8List? live, bool useTimes = true]) => [
    for (final d in catalog.schedule.departures(
      catalog,
      'renfe:$stop',
      now,
      live == null ? const {} : GtfsRealtime.tripUpdates(live, now, prefix: 'renfe', useTimes: useTimes),
    ))
      (d.time.toIso8601String().substring(8, 16), d.live),
  ];

  test('the delay at the next stop applies from there on', () {
    expect(departures('05777'), [('11T07:10', false)]);
    final late = feed('out', stop: '05777', time: DateTime.utc(2027, 1, 11, 7, 14));
    expect(departures('05777', late), [('11T07:14', true)]);
  });

  test('of a feed with wrong times only the delays are used', () {
    final live = feed('soria', stop: '70200', delay: 300, time: DateTime.utc(2027, 1, 11, 5));
    expect(departures('70200', live, false), [('11T07:46', true)]);
    final early = feed('soria', stop: '70200', time: DateTime.utc(2027, 1, 11, 7, 31), date: '20270111');
    expect(departures('70200', early, false), [('11T07:41', false)]);
    expect(departures('70200', feed('soria', cancelled: true), false), isEmpty);
  });

  test('an impossible lead is ignored', () {
    expect(departures('70200', feed('soria', stop: '70200', delay: -7140)), [('11T07:41', false)]);
    final dated = feed('soria', stop: '70200', time: DateTime.utc(2027, 1, 11, 5, 42), date: '20270111');
    expect(departures('70200', dated), [('11T07:41', false)]);
  });

  test("today's train does not show again as yesterday's, a day late", () {
    final live = feed('part', stop: '70200', time: DateTime.utc(2027, 1, 12, 7, 45));
    final tomorrow = DateTime.utc(2027, 1, 12, 7, 5);
    // Make the same trip run on both days.
    final data = jsonDecode(jsonEncode(buildRenfe(cercanias, longDistance, provinces).data));
    final part = (data['schedule']['trips'] as List).firstWhere((t) => t[0] == 'part')[1];
    data['schedule']['services']['2027-01-11'] = [part];
    final c = GtfsCatalog(data);
    final found = c.schedule.departures(
      c,
      'renfe:70200',
      tomorrow,
      GtfsRealtime.tripUpdates(live, now, prefix: 'renfe'),
    );
    expect([for (final d in found) (d.time, d.live)], [(DateTime.utc(2027, 1, 12, 7, 45), true)]);
  });

  test('cancelled trains and skipped stops are left out', () {
    expect(departures('05777', feed('out', cancelled: true)), isEmpty);
    expect(departures('05777', feed('out', stop: '05777', skipped: true)), isEmpty);
  });

  test('only alerts of the region are kept, titled by their description', () {
    List<int> alert(String text, List<(int, Object)> affected) => message([
      (1, 'a'),
      (
        5,
        message([
          (5, message(affected)),
          (
            11,
            message([
              (1, message([(1, text)])),
            ]),
          ),
        ]),
      ),
    ]);
    final bytes = Uint8List.fromList(
      message([
        (2, alert('Works in León', [(2, '47T0002C1')])),
        (2, alert('Works in Barcelona', [(2, '51T0001R1')])),
        (2, alert('Lift in Valladolid', [(5, '10600')])),
        (2, alert('Lift in Madrid', [(5, '17000')])),
      ]),
    );
    final found = RenfeSource.regional(catalog, GtfsRealtime.alerts(bytes, now, prefix: 'renfe'));
    expect([for (final Alert a in found) a.title], ['Works in León', 'Lift in Valladolid']);
    expect(found.first.lineIds, {'renfe:47C1'});
    expect(found.first.description, isNull);
    expect(found.last.stopIds, {'renfe:10600'});
  });
}
