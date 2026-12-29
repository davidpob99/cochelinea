import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'models.dart';

const mechanicalBikeColor = Color(0xFFFF6720); // BIKI's orange.
const electricBikeColor = Color(0xFF5AD2B8);
const freeDockColor = Color(0xFFD5D8DE);

const _steps = 24;
const _size = 20.0; // Logical pixels: as wide as the circle of a stop.

/// Parts of the ring, out of 24, for mechanical and electric bikes; the rest are free docks.
/// Rounded so that few images are needed, but one bike or one free dock always shows.
(int, int) ringSteps(BikeStation s) {
  final bikes = s.mechanical + s.electric;
  if (bikes == 0) return (0, 0);
  final kinds = (s.mechanical > 0 ? 1 : 0) + (s.electric > 0 ? 1 : 0);
  final filled = s.docks == 0 ? _steps : (_steps * bikes / (bikes + s.docks)).round().clamp(kinds, _steps - 1);
  if (s.electric == 0) return (filled, 0);
  if (s.mechanical == 0) return (0, filled);
  final mechanical = (filled * s.mechanical / bikes).round().clamp(1, filled - 1);
  return (mechanical, filled - mechanical);
}

/// Name of the map image of a ring.
String stationIconName((int, int) steps) => 'station-${steps.$1}-${steps.$2}';

/// PNG with a bike inside a ring split into mechanical bikes, electric bikes and free docks.
Future<Uint8List> stationIcon((int, int) steps, double pixelRatio) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(pixelRatio);
  const center = Offset(_size / 2, _size / 2), stroke = 3.0;
  const radius = _size / 2 - stroke / 2;
  canvas.drawCircle(center, radius, Paint()..color = Colors.white);
  final ring = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = stroke;
  canvas.drawCircle(center, radius, ring..color = freeDockColor);
  final rect = Rect.fromCircle(center: center, radius: radius);
  const step = 2 * pi / _steps, top = -pi / 2;
  final (mechanical, electric) = steps;
  if (mechanical > 0) canvas.drawArc(rect, top, mechanical * step, false, ring..color = mechanicalBikeColor);
  if (electric > 0) {
    canvas.drawArc(rect, top + mechanical * step, electric * step, false, ring..color = electricBikeColor);
  }

  const icon = Icons.directions_bike;
  final bike = TextPainter(
    textDirection: TextDirection.ltr,
    text: TextSpan(
      text: String.fromCharCode(icon.codePoint),
      style: TextStyle(
        fontFamily: icon.fontFamily,
        package: icon.fontPackage,
        fontSize: 12,
        height: 1,
        color: mechanicalBikeColor,
      ),
    ),
  )..layout();
  bike.paint(canvas, center - Offset(bike.width / 2, bike.height / 2));
  bike.dispose();

  final picture = recorder.endRecording();
  final side = (_size * pixelRatio).ceil();
  final image = await picture.toImage(side, side);
  picture.dispose();
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return png!.buffer.asUint8List();
}
