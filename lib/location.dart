import 'package:geolocator/geolocator.dart';

/// Where the user is, asking for permission if needed; null without it.
Future<Position?> currentPosition() async {
  var permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
  if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) return null;
  return Geolocator.getCurrentPosition();
}
