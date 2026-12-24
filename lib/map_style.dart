import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'i18n.dart';

const _styles = 'https://tiles.openfreemap.org/styles';
final _cache = <String, Future<String>>{};

/// The dark style is nearly black on black; these colors, by layer id, set streets and buildings apart.
const _darkPaint = {
  'background': {'background-color': '#1d1e22'},
  'water': {'fill-color': '#15303f'},
  'waterway': {'line-color': '#1d4155'},
  'water_name': {'text-color': '#86adc4', 'text-halo-color': '#15303f'},
  'landuse_residential': {'fill-color': '#22242a'},
  'landcover_wood': {'fill-color': '#22352a'},
  'landuse_park': {'fill-color': '#22352a'},
  'building': {'fill-color': '#30333b', 'fill-outline-color': '#4a4e59'},
  'road_area_pier': {'fill-color': '#1d1e22'},
  'road_pier': {'line-color': '#1d1e22'},
  'highway_path': {'line-color': '#454953'},
  'highway_minor': {'line-color': '#555a66'},
  'highway_major_casing': {'line-color': '#2a2c33'},
  'highway_major_inner': {'line-color': '#717786'},
  'highway_major_subtle': {'line-color': '#5c616d'},
  'highway_motorway_casing': {'line-color': '#2a2c33'},
  'highway_motorway_inner': {'line-color': '#8c8468'},
  'highway_motorway_subtle': {'line-color': '#6e6956'},
  'railway': {'line-color': '#4d515c'},
  'railway_minor': {'line-color': '#4d515c'},
  'railway_transit': {'line-color': '#4d515c'},
  'highway_name_other': {'text-color': '#b4b8c4', 'text-halo-color': '#1d1e22'},
  'highway_name_motorway': {'text-color': '#d0d3dc'},
  'boundary_state': {'line-color': '#6a6e7a'},
  'boundary_country_z0-4': {'line-color': '#7d818e'},
  'boundary_country_z5-': {'line-color': '#7d818e'},
};
const _darkPlaceName = {'text-color': '#d0d3dc', 'text-halo-color': '#1d1e22'};

/// Style JSON for [brightness] with labels in the app language (the styles use English names).
Future<String> localizedStyle(Brightness brightness) =>
    _cache.putIfAbsent('${lang.value}-${brightness.name}', () async {
      final dark = brightness == Brightness.dark;
      final url = '$_styles/${dark ? 'dark' : 'liberty'}';
      var json = utf8.decode((await http.get(Uri.parse(url))).bodyBytes);
      if (dark) json = recolorDark(json);
      return lang.value == 'es' ? json.replaceAll('"name_en"', '"name:es"') : json;
    });

String recolorDark(String json) {
  final style = jsonDecode(json) as Map<String, dynamic>;
  for (final Map layer in style['layers']) {
    final String id = layer['id'];
    final paint = id.startsWith('place_') ? _darkPlaceName : _darkPaint[id];
    if (paint != null) layer['paint'] = {...?layer['paint'] as Map?, ...paint};
  }
  return jsonEncode(style);
}
