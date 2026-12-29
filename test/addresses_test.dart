import 'dart:convert';
import 'dart:io';

import 'package:cochelinea/planner/addresses.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Real answers of 26 Dec 2026, cut down.
  final answers = jsonDecode(File('test/fixtures/cartociudad.json').readAsStringSync());
  final original = Addresses.fetch;
  final asked = <Uri>[];
  setUp(() {
    asked.clear();
    Addresses.fetch = (url) async {
      asked.add(url);
      return answers[url.pathSegments.last];
    };
  });
  tearDown(() => Addresses.fetch = original);

  test('names, towns and places', () async {
    final found = await Addresses.search('calle vitoria 50');
    expect(
      [for (final a in found) (a.name, a.area, a.point != null)],
      [
        ('Calle Vitoria 50', 'Burgos', true),
        ('Plaza Mayor', 'Modúbar de la Cuesta (Carcedo de Burgos), Burgos', false),
        ('Viales Hospital Universitario Rio Hortega', 'Valladolid', false),
        ('Centro Comercial Vallsur', 'Valladolid', true),
      ],
    );
  });

  test('only what lacks a place is asked for', () async {
    final found = await Addresses.search('plaza mayor');
    asked.clear();
    expect(await Addresses.locate(found[0]), found[0].point);
    expect(asked, isEmpty);
    expect(await Addresses.locate(found[1]), (lat: 42.34110469233856, lon: -3.701800480921315));
    expect(asked.single.queryParameters, containsPair('id', '90720000037'));
  });

  test('a place still unknown is an error, not the point 0, 0', () async {
    final found = await Addresses.search('plaza mayor');
    Addresses.fetch = (_) async => {'lat': 0.0, 'lng': 0.0};
    expect(Addresses.locate(found[1]), throwsException);
  });

  test('symbols that break the server are not sent', () async {
    await Addresses.search('  C/ "Mayor" & León, 5-7 1º ');
    expect(asked.single.queryParameters['q'], 'C/ Mayor León, 5-7 1º');
    asked.clear();
    expect(await Addresses.search('"&"'), isEmpty);
    expect(asked, isEmpty);
  });

  test('capitals become readable', () {
    expect(readable('PLAZA DE LA CRUZ'), 'Plaza de la Cruz');
    expect(readable('LA RONDA 14 D'), 'La Ronda 14 D');
    expect(readable('CALLE RAMÓN Y CAJAL S/N'), 'Calle Ramón y Cajal S/N');
    expect(readable('AVENIDA JUAN XXIII'), 'Avenida Juan XXIII');
    expect(readable('Centro Comercial'), 'Centro Comercial');
  });
}
