import 'dart:convert';
import 'dart:typed_data';

import '../models.dart';

/// Live state of a trip.
class TripDelay {
  final bool cancelled;

  /// Stop sequences the bus will not serve.
  final Set<int> skipped;

  /// Reported passing time or delay by stop sequence, in order; both null = no data from there on.
  final List<({int sequence, DateTime? time, Duration? delay})> updates;

  /// The same for feeds that tell the stops by id instead of by sequence.
  final Set<String> skippedStops;
  final List<({String stop, DateTime? time, Duration? delay})> stopUpdates;

  const TripDelay({
    this.cancelled = false,
    this.skipped = const {},
    this.updates = const [],
    this.skippedStops = const {},
    this.stopUpdates = const [],
  });

  /// With the ids of [stops] turned into their [sequences].
  TripDelay on(List<String> stops, List<int> sequences) {
    if (skippedStops.isEmpty && stopUpdates.isEmpty) return this;
    return TripDelay(
      cancelled: cancelled,
      skipped: {
        ...skipped,
        for (final (i, s) in stops.indexed)
          if (skippedStops.contains(s)) sequences[i],
      },
      updates: [
        ...updates,
        for (final u in stopUpdates)
          if (stops.indexOf(u.stop) case final i when i >= 0) (sequence: sequences[i], time: u.time, delay: u.delay),
      ]..sort((a, b) => a.sequence - b.sequence),
    );
  }

  /// Delay at a stop: the one reported at it or at the closest previous stop.
  Duration? delayAt(int sequence, DateTime? Function(int sequence) scheduled) {
    final u = updates.where((u) => u.sequence <= sequence).lastOrNull;
    if (u == null) return null;
    final planned = scheduled(u.sequence);
    if (u.time != null && planned != null) return u.time!.difference(planned);
    return u.delay;
  }
}

/// Decoder of the GTFS Realtime messages the app uses.
/// https://gtfs.org/documentation/realtime/proto/
class GtfsRealtime {
  /// Older feeds are ignored.
  static const maxAge = Duration(minutes: 3);

  static String key(String tripId, String isoDate) => '$tripId|$isoDate';

  /// Live trips by [key]. Trips without a date use an empty one. Stop ids get the source's
  /// [prefix]. With [preferDelay], the time is only used where there is no delay.
  static Map<String, TripDelay> tripUpdates(
    Uint8List bytes,
    DateTime now, {
    String prefix = '',
    bool preferDelay = false,
  }) {
    final feed = _Message(bytes);
    final sent = feed.message(1)?.integer(3);
    if (sent == null || now.difference(_time(sent)) > maxAge) return const {};
    final out = <String, TripDelay>{};
    for (final entity in feed.messages(2)) {
      final update = entity.message(3);
      final trip = update?.message(1);
      final id = trip?.text(1);
      if (id == null) continue;
      final date = trip!.text(3);
      final skipped = <int>{};
      final updates = <({int sequence, DateTime? time, Duration? delay})>[];
      final skippedStops = <String>{};
      final stopUpdates = <({String stop, DateTime? time, Duration? delay})>[];
      for (final stop in update!.messages(2)) {
        final sequence = stop.integer(1), id = stop.text(4);
        if (sequence == null && id == null) continue;
        final relationship = stop.integer(5) ?? 0;
        if (relationship == 1) {
          sequence != null ? skipped.add(sequence) : skippedStops.add('$prefix:$id');
          continue;
        }
        final event = stop.message(3) ?? stop.message(2);
        final seconds = event?.integer(2), late = event?.integer(1);
        if (relationship != 2 && seconds == null && late == null) continue;
        final delay = relationship == 2 || late == null ? null : Duration(seconds: late);
        final time = relationship == 2 || seconds == null || (preferDelay && delay != null) ? null : _time(seconds);
        if (sequence != null) {
          updates.add((sequence: sequence, time: time, delay: delay));
        } else {
          stopUpdates.add((stop: '$prefix:$id', time: time, delay: delay));
        }
      }
      final iso = date == null || date.length != 8
          ? ''
          : '${date.substring(0, 4)}-${date.substring(4, 6)}-${date.substring(6)}';
      out[key(id, iso)] = TripDelay(
        cancelled: trip.integer(4) == 3,
        skipped: skipped,
        updates: updates..sort((a, b) => a.sequence - b.sequence),
        skippedStops: skippedStops,
        stopUpdates: stopUpdates,
      );
    }
    return out;
  }

  /// Alerts in force. Ids get the source's [prefix].
  static List<Alert> alerts(Uint8List bytes, DateTime now, {required String prefix}) {
    final out = <Alert>[];
    for (final entity in _Message(bytes).messages(2)) {
      final alert = entity.message(5);
      final header = alert?.message(10)?.message(1)?.text(1)?.trim() ?? '';
      final description = alert?.message(11)?.message(1)?.text(1)?.trim();
      final title = header.isNotEmpty ? header : description ?? '';
      if (title.isEmpty) continue;
      final periods = alert!.messages(1);
      final active = periods.any((p) {
        final start = p.integer(1) ?? 0, end = p.integer(2) ?? 0;
        return !now.isBefore(_time(start)) && (end == 0 || now.isBefore(_time(end)));
      });
      if (periods.isNotEmpty && !active) continue;
      final affected = alert.messages(5);
      out.add(
        Alert(
          title: title,
          description: header.isEmpty ? null : description,
          lineIds: {
            for (final a in affected)
              if (a.text(2) case final id?) '$prefix:$id',
          },
          stopIds: {
            for (final a in affected)
              if (a.text(5) case final id?) '$prefix:$id',
          },
          suspended: alert.integer(7) == 1,
        ),
      );
    }
    return out;
  }

  static DateTime _time(int seconds) => DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);
}

/// Fields of a protobuf message by number.
class _Message {
  final _fields = <int, List<Object>>{};

  _Message(Uint8List bytes) {
    var i = 0;
    int varint() {
      // No bit shifts over 32 bits: they are truncated on web.
      var value = 0, low = 0, scale = 1;
      for (var n = 0; ; n++) {
        final byte = bytes[i++];
        final part = byte & 0x7F;
        if (n < 5) low = (low + part * scale) % 0x100000000;
        if (n < 7) value += part * scale;
        if (n < 7) scale *= 128;
        // Negative numbers take 10 bytes; the ones used here fit in 32 bits.
        if (byte < 0x80) return n == 9 ? low.toSigned(32) : value;
      }
    }

    while (i < bytes.length) {
      final tag = varint();
      final Object? value;
      switch (tag & 7) {
        case 0:
          value = varint();
        case 1:
          i += 8;
          value = null;
        case 2:
          final length = varint();
          value = Uint8List.sublistView(bytes, i, i + length);
          i += length;
        case 5:
          i += 4;
          value = null;
        default:
          throw FormatException('Unknown protobuf wire type ${tag & 7}');
      }
      if (value != null) _fields.putIfAbsent(tag >> 3, () => []).add(value);
    }
  }

  int? integer(int field) => _fields[field]?.last as int?;

  String? text(int field) {
    final bytes = _fields[field]?.last as Uint8List?;
    return bytes == null || bytes.isEmpty ? null : utf8.decode(bytes, allowMalformed: true);
  }

  _Message? message(int field) => messages(field).lastOrNull;

  List<_Message> messages(int field) => [
    for (final bytes in _fields[field] ?? const <Object>[]) _Message(bytes as Uint8List),
  ];
}
