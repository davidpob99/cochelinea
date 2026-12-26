import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final lang = ValueNotifier(PlatformDispatcher.instance.locale.languageCode == 'es' ? 'es' : 'en');

Future<void> loadLang() async {
  final saved = (await SharedPreferences.getInstance()).getString('lang');
  if (saved != null) lang.value = saved;
}

Future<void> setLang(String code) async {
  lang.value = code;
  (await SharedPreferences.getInstance()).setString('lang', code);
  WidgetsBinding.instance.reassembleApplication(); // rebuild const widgets too
}

/// English text is the key.
String t(String en) => lang.value == 'es' ? _es[en] ?? en : en;

const _es = {
  'Map': 'Mapa',
  'Downloading data…': 'Descargando datos…',
  'Favorites': 'Favoritos',
  'Lines': 'Líneas',
  'Card': 'Tarjeta',
  'Alerts': 'Alertas',
  'Settings': 'Ajustes',
  'Language': 'Idioma',
  'My alerts': 'Mis alertas',
  'Could not load alerts': 'No se pudieron cargar las alertas',
  'No service changes on your favorite lines.': 'No hay afectaciones en tus líneas favoritas.',
  'No service changes in this province.': 'No hay afectaciones en esta provincia.',
  'Service suspended': 'Servicio suspendido',
  'Transport card': 'Tarjeta de transporte',
  'Name': 'Nombre',
  'Card number': 'Número de tarjeta',
  'Cancel': 'Cancelar',
  'Save': 'Guardar',
  'Edit': 'Editar',
  'Remove': 'Eliminar',
  'My card': 'Mi tarjeta',
  'Add your transport card to show its QR code.': 'Añade tu tarjeta de transporte para mostrar su código QR.',
  'Add card': 'Añadir tarjeta',
  'No upcoming departures': 'No hay próximas salidas',
  'Live': 'Tiempo real',
  'Scheduled': 'Horario programado',
  'Timetable': 'Horarios',
  'No service on this day': 'No hay servicio este día',
  'Timetable not published yet': 'Horario aún no publicado',
  'Could not load timetable': 'No se pudieron cargar los horarios',
  'To': 'Dirección',
  'Tap the star on a stop to add it here.': 'Pulsa la estrella de una parada para añadirla aquí.',
  'My favorites': 'Mis favoritos',
  'Could not load departures': 'No se pudieron cargar las salidas',
  'Stops': 'Paradas',
  'Stop': 'Parada',
  'Could not load lines': 'No se pudieron cargar las líneas',
  'Search line': 'Busca una línea',
  'All': 'Todas',
  'All operators': 'Todos los operadores',
  'My favorite lines': 'Mis líneas favoritas',
  'Tap the star on a line to add it here.': 'Pulsa la estrella de una línea para añadirla aquí.',
  'No lines found.': 'No se han encontrado líneas.',
  'Could not load stop': 'No se pudo cargar la parada',
  'Next departures': 'Próximas salidas',
  'Zoom in to see stops': 'Acerca el mapa para ver paradas',
  'About': 'Acerca de',
  'Real time': 'Tiempo real',
  'Search line or stop': 'Busca una línea o parada',
  'No results.': 'Sin resultados.',
  'Unofficial app. It does not represent the Junta de Castilla y León, AUVASA, Burgos City Council or any other public entity.':
      'App no oficial. No representa a la Junta de Castilla y León, a AUVASA, al Ayuntamiento de Burgos ni a ninguna otra entidad pública.',
  'Data sources': 'Orígenes de los datos',
  'Metropolitan and regional buses: lines, stops, timetables and live times. Official website of the Junta de Castilla y León.':
      'Autobuses metropolitanos y regionales: líneas, paradas, horarios y tiempo real. Web oficial de la Junta de Castilla y León.',
  'City buses of Valladolid: lines, stops, timetables, live times and alerts. Source: AUVASA. Data adapted for this app.':
      'Autobuses urbanos de Valladolid: líneas, paradas, horarios, tiempo real y avisos. Fuente: AUVASA. Datos adaptados para esta app.',
  'City buses of Burgos: lines, stops, timetables and live times. Source: Burgos City Council. Data adapted for this app.':
      'Autobuses urbanos de Burgos: líneas, paradas, horarios y tiempo real. Fuente: Ayuntamiento de Burgos. Datos adaptados para esta app.',
  'Official website': 'Web oficial',
  'Open data': 'Datos abiertos',
  'License: CC BY 3.0 ES': 'Licencia: CC BY 3.0 ES',
  'Map by OpenFreeMap, with data © OpenStreetMap contributors.':
      'Mapa de OpenFreeMap, con datos © colaboradores de OpenStreetMap.',
  'This QR does not replace the official app.': 'Este QR no sustituye a la app oficial.',
  'Source code': 'Código fuente',
  'Report a problem': 'Informar de un problema',
  'Privacy policy': 'Política de privacidad',
  'New version available': 'Nueva versión disponible',
  'Update': 'Actualizar',
  'Not now': 'Ahora no',
  'License: GPL-3.0':'Licencia: GPL-3.0',
  'Free software under the GPL-3.0 license, without any warranty.':
      'Software libre bajo licencia GPL-3.0, sin ninguna garantía.',
};
