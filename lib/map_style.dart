import 'dart:convert';

import 'package:http/http.dart' as http;

import 'i18n.dart';

const _styleUrl = 'https://tiles.openfreemap.org/styles/liberty';
final _cache = <String, Future<String>>{};

/// Liberty style JSON with labels in the app language (Liberty uses English names).
Future<String> localizedStyle() => _cache.putIfAbsent(lang.value, () async {
  final json = utf8.decode((await http.get(Uri.parse(_styleUrl))).bodyBytes);
  return lang.value == 'es' ? json.replaceAll('"name_en"', '"name:es"') : json;
});
