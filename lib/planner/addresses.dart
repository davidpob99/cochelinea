import '../sources/gtfs_source.dart';
import 'planner.dart';

/// A street, house number, town or landmark of CartoCiudad.
class Address {
  final String id, type;

  /// "Calle Vitoria 50" and "Burgos".
  final String name, area;

  /// As CartoCiudad writes it, to ask for its [point].
  final String query;

  /// Null for what has no single place, such as a street without a number: see [Addresses.locate].
  final Point? point;

  const Address({
    required this.id,
    required this.type,
    required this.name,
    required this.area,
    required this.query,
    this.point,
  });

  factory Address.fromJson(Map j) {
    final text = (j['address'] as String).trim(), province = j['province'] as String? ?? '';
    // "PLAZA MAYOR, Modúbar de la Cuesta (Carcedo de Burgos)" or "CAMINO TUDELA (Laguna de Duero)".
    final parts = RegExp(r'^(.+), ([^,]+)$').firstMatch(text) ?? RegExp(r'^(.+) \(([^()]+)\)$').firstMatch(text);
    final town = parts?[2] ?? '';
    return Address(
      id: '${j['id']}',
      type: j['type'],
      name: readable(parts?[1] ?? text),
      area: {town, province}.where((s) => s.isNotEmpty).join(', '),
      query: text,
      point: _point(j),
    );
  }

  String get fullName => area.isEmpty ? name : '$name, $area';
}

/// Zeros mean that the place is not given.
Point? _point(Map j) {
  final lat = (j['lat'] as num?)?.toDouble() ?? 0, lon = (j['lng'] as num?)?.toDouble() ?? 0;
  return lat == 0 && lon == 0 ? null : (lat: lat, lon: lon);
}

/// Addresses of Castilla y León, from the geocoder of the Instituto Geográfico Nacional.
class Addresses {
  static Future<dynamic> _get(Uri url) => getJson('$url', timeout: const Duration(seconds: 6));

  /// Replaceable in tests.
  static Future<dynamic> Function(Uri url) fetch = _get;

  // Filtering by region instead leaves out the landmarks.
  static const _provinces = 'Ávila,Burgos,León,Palencia,Salamanca,Segovia,Soria,Valladolid,Zamora';

  static Uri _url(String path, Map<String, String> params) =>
      Uri.https('www.cartociudad.es', '/geocoder/api/geocoder/$path', params);

  /// Quotes and other symbols make the server fail.
  static String _clean(String q) =>
      q.replaceAll(RegExp(r'[^\p{L}\p{N},.\-/ºª]+', unicode: true), ' ').trim();

  static Future<List<Address>> search(String q) async {
    final clean = _clean(q);
    if (clean.isEmpty) return const [];
    final found = await fetch(_url('candidates', {'q': clean, 'limit': '8', 'provincia_filter': _provinces}));
    return [for (final j in found) Address.fromJson(j)];
  }

  static Future<Point> locate(Address a) async {
    if (a.point case final point?) return point;
    final found = await fetch(_url('find', {'q': _clean(a.query), 'type': a.type, 'id': a.id}));
    return _point(found) ?? (throw Exception('CartoCiudad does not place ${a.type} ${a.id}'));
  }
}

const _small = {'de', 'del', 'la', 'las', 'el', 'los', 'y', 'en', 'al'};
final _roman = RegExp(r'^M*(CM|CD|D?C{0,3})(XC|XL|L?X{0,3})(IX|IV|V?I{0,3})$');

/// "PLAZA DE JUAN XXIII" → "Plaza de Juan XXIII". Words with lowercase are left as they are.
String readable(String text) => text.replaceAllMapped(RegExp(r'\p{L}+', unicode: true), (m) {
  final word = m[0]!, lower = word.toLowerCase();
  if (word != word.toUpperCase()) return word;
  if (m.start > 0 && _small.contains(lower)) return lower;
  if (word.length == 1 || _roman.hasMatch(word)) return word;
  return word[0] + lower.substring(1);
});
