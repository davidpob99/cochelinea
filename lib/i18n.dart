import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final lang = ValueNotifier(
  PlatformDispatcher.instance.locale.languageCode == 'es' ? 'es' : 'en',
);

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
  'No service changes on your favorite lines.':
      'No hay afectaciones en tus líneas favoritas.',
  'No service changes in this province.':
      'No hay afectaciones en esta provincia.',
  'Service suspended': 'Servicio suspendido',
  'Transport card': 'Tarjeta de transporte',
  'Name': 'Nombre',
  'Card number': 'Número de tarjeta',
  'Cancel': 'Cancelar',
  'Save': 'Guardar',
  'Edit': 'Editar',
  'Remove': 'Eliminar',
  'My card': 'Mi tarjeta',
  'Add your transport card to show its QR code.':
      'Añade tu tarjeta de transporte para mostrar su código QR.',
  'Add card': 'Añadir tarjeta',
  'No upcoming departures': 'No hay próximas salidas',
  'Live': 'Tiempo real',
  'Scheduled': 'Horario programado',
  'Timetable': 'Horarios',
  'No service on this day': 'No hay servicio este día',
  'Next departure': 'Próxima salida',
  'No more departures today': 'Sin salidas hoy',
  'Next published departure': 'Próxima salida publicada',
  'No departures published until': 'Sin salidas publicadas hasta el',
  'Timetable not published yet': 'Horario aún no publicado',
  'Could not load timetable': 'No se pudieron cargar los horarios',
  'To': 'Dirección',
  'Tap the star on a stop to add it here.':
      'Pulsa la estrella de una parada para añadirla aquí.',
  'My favorites': 'Mis favoritos',
  'Could not load departures': 'No se pudieron cargar las salidas',
  'Stops': 'Paradas',
  'Stop': 'Parada',
  'stops': 'paradas',
  'Route': 'Recorrido',
  'All routes': 'Todos los recorridos',
  'Station': 'Estación',
  'Buses': 'Buses',
  'Trains': 'Trenes',
  'Bikes': 'Bicis',
  'Bike stations': 'Estaciones de bicis',
  'Mechanical bikes': 'Bicis mecánicas',
  'Electric bikes': 'Bicis eléctricas',
  'Free docks': 'Huecos libres',
  'Could not load station': 'No se pudo cargar la estación',
  'Bikes cannot be taken from this station now.':
      'Ahora no se pueden coger bicis en esta estación.',
  'Bikes cannot be returned to this station now.':
      'Ahora no se pueden dejar bicis en esta estación.',
  'Could not load lines': 'No se pudieron cargar las líneas',
  'Search line': 'Busca una línea',
  'All': 'Todas',
  'All operators': 'Todos los operadores',
  'Urban': 'Urbana',
  'Urban lines': 'Urbanas',
  'Shuttles and university': 'Lanzaderas y universidad',
  'University': 'Universidad',
  'Early morning': 'Matinales',
  'Industrial estates': 'Polígonos',
  'Night owl': 'Búho',
  'Night': 'Nocturna',
  'Night lines': 'Nocturnas',
  'Football': 'Fútbol',
  'Metropolitan': 'Metropolitana',
  'Metropolitan lines': 'Metropolitanas',
  'Regular without booking': 'Regular sin reserva',
  'Regular lines without booking': 'Regulares sin reserva',
  'Regular with booking': 'Regular con reserva',
  'Regular lines with booking': 'Regulares con reserva',
  'On demand': 'A la demanda',
  'Shared with school transport': 'Prestación conjunta',
  'Other': 'Otra',
  'Other lines': 'Otras',
  'Phone': 'Teléfono',
  'Website': 'Web',
  'Book': 'Reservar',
  'My favorite lines': 'Mis líneas favoritas',
  'Tap the star on a line to add it here.':
      'Pulsa la estrella de una línea para añadirla aquí.',
  'No lines found.': 'No se han encontrado líneas.',
  'Could not load stop': 'No se pudo cargar la parada',
  'Next departures': 'Próximas salidas',
  'Zoom in to see stops': 'Acerca el mapa para ver paradas',
  'About': 'Acerca de',
  'Real time': 'Tiempo real',
  'Search line, stop or station': 'Busca una línea, parada o estación',
  'No results.': 'Sin resultados.',
  'Unofficial app. It does not represent any public entity.':
      'App no oficial. No representa a ninguna entidad pública.',
  'Data sources': 'Orígenes de los datos',
  'Metropolitan and regional buses: lines, stops, timetables and live times. Official website of the Junta de Castilla y León. Data adapted for this app.': 'Autobuses metropolitanos y regionales: líneas, paradas, horarios y tiempo real. Web oficial de la Junta de Castilla y León. Datos adaptados para esta app.',
  'City buses of Valladolid: lines, stops, timetables, live times and alerts. Source: AUVASA. Data adapted for this app.': 'Autobuses urbanos de Valladolid: líneas, paradas, horarios, tiempo real y avisos. Fuente: AUVASA. Datos adaptados para esta app.',
  'City buses of Burgos: lines, stops, timetables and live times. Source: Burgos City Council. Data adapted for this app.': 'Autobuses urbanos de Burgos: líneas, paradas, horarios y tiempo real. Fuente: Ayuntamiento de Burgos. Datos adaptados para esta app.',
  'City buses of Aranda de Duero: lines, stops and timetables. Source: Aranda de Duero City Council, EUPL 1.2 license. Data adapted for this app.': 'Autobuses urbanos de Aranda de Duero: líneas, paradas y horarios. Fuente: Ayuntamiento de Aranda de Duero, licencia EUPL 1.2. Datos adaptados para esta app.',
  'City buses of Salamanca: lines, stops, timetables and live times. Sources: MITRAMS (National Access Point) and Salamanca de Transportes. Data adapted for this app.': 'Autobuses urbanos de Salamanca: líneas, paradas, horarios y tiempo real. Fuentes: MITRAMS (Punto de Acceso Nacional) y Salamanca de Transportes. Datos adaptados para esta app.',
  'City buses of León: lines, stops and timetables. Sources: MITRAMS (National Access Point) and ALSA. Data adapted for this app.': 'Autobuses urbanos de León: líneas, paradas y horarios. Fuentes: MITRAMS (Punto de Acceso Nacional) y ALSA. Datos adaptados para esta app.',
  'City buses of Palencia: lines, stops and timetables. Sources: MITRAMS (National Access Point) and ALSA. Data adapted for this app.': 'Autobuses urbanos de Palencia: líneas, paradas y horarios. Fuentes: MITRAMS (Punto de Acceso Nacional) y ALSA. Datos adaptados para esta app.',
  'Cercanías, Proximidad, Regional and Avant trains that stop in Castilla y León: lines, stations, timetables, live times and alerts. Source: Renfe Operadora, CC BY 4.0. Data adapted for this app.': 'Trenes de Cercanías, Proximidad, Regional y Avant con parada en Castilla y León: líneas, estaciones, horarios, tiempo real y avisos. Fuente: Renfe Operadora, CC BY 4.0. Datos adaptados para esta app.',
  'Public bikes of Valladolid: stations, bikes and free docks in real time. Source: BIKI (AUVASA). Data adapted for this app.': 'Bicis públicas de Valladolid: estaciones, bicis y huecos libres en tiempo real. Fuente: BIKI (AUVASA). Datos adaptados para esta app.',
  'Official website': 'Web oficial',
  'Directions': 'Cómo llegar',
  'Directions to here': 'Cómo llegar hasta aquí',
  'Directions from here': 'Cómo llegar desde aquí',
  'From': 'Origen',
  'Bike': 'Bici',
  'Favorite place': 'Sitio favorito',
  'Favorite places': 'Sitios favoritos',
  'Home': 'Casa',
  'Work': 'Trabajo',
  'Add home': 'Añadir casa',
  'Add work': 'Añadir trabajo',
  'Add another place': 'Añadir otro sitio',
  'Rename': 'Cambiar nombre',
  'Change location': 'Cambiar ubicación',
  'Destination': 'Destino',
  'Swap': 'Intercambiar',
  'Leave now': 'Salir ahora',
  'Choose a place': 'Elige un lugar',
  'My location': 'Mi ubicación',
  'Point on the map': 'Punto del mapa',
  'Choose on the map': 'Elegir en el mapa',
  'Use this point': 'Usar este punto',
  'Search address': 'Busca una dirección',
  'Could not load addresses': 'No se pudieron cargar las direcciones',
  'Could not find where it is. Choose it on the map.':
      'No se ha podido situar. Elígelo en el mapa.',
  'Looking for routes…': 'Buscando rutas…',
  'Routes': 'Rutas',
  'Direct': 'Directo',
  '1 change': '1 transbordo',
  'changes': 'transbordos',
  'Arrival': 'Llegada',
  'Walk to': 'Camina hasta',
  'Walk to the destination': 'Camina hasta el destino',
  'Walk to the bike station': 'Camina hasta la estación de bicis',
  'Take a bike at': 'Coge una bici en',
  'Return it at': 'Déjala en',
  'mechanical': 'mecánicas',
  'electric': 'eléctricas',
  'free docks': 'huecos libres',
  'Check then if there are bikes': 'Comprueba entonces si hay bicis',
  'Check then if there are free docks':
      'Comprueba entonces si hay huecos libres',
  'stops in between': 'paradas intermedias',
  'No routes found.': 'No se han encontrado rutas.',
  'There are no stops near the origin.': 'No hay paradas cerca del origen.',
  'There are no stops near the destination.':
      'No hay paradas cerca del destino.',
  'Without timetable for that day:': 'Sin horario para ese día:',
  'Your location is not available. Choose another place.':
      'Tu ubicación no está disponible. Elige otro lugar.',
  'Scheduled times, without delays. Walks and bike rides are estimated in a straight line.': 'Horario programado, sin contar retrasos. Los tramos a pie y en bici son una estimación en línea recta.',
  'Open data': 'Datos abiertos',
  'Search for addresses in Directions: CartoCiudad CC-BY 4.0 scne.es (Instituto Geográfico Nacional).':
      'Búsqueda de direcciones en «Cómo llegar»: CartoCiudad CC-BY 4.0 scne.es (Instituto Geográfico Nacional).',
  'Map by OpenFreeMap, with data © OpenStreetMap contributors.':
      'Mapa de OpenFreeMap, con datos © colaboradores de OpenStreetMap.',
  'This QR does not replace the official app.':
      'Este QR no sustituye a la app oficial.',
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
