# Coche de Línea - Transporte Metropolitano de Castilla y León

<p align="center">
  <img src="web/icons/Icon-512.png" alt="Logo de Coche de Línea" width="160">
</p>

<p align="center">
  <a href="https://cochedelinea.es/"><img src="https://img.shields.io/badge/Web_app-Abrir-4B0D1A?style=for-the-badge" alt="Abrir la web app"></a>
  <a href="https://play.google.com/store/apps/details?id=es.davidpob99.cochelinea"><img src="https://img.shields.io/badge/Google_Play-Descargar-01875F?style=for-the-badge&logo=googleplay&logoColor=white" alt="Descargar en Google Play"></a>
  <a href="https://apps.obtainium.imranr.dev/redirect?r=obtainium%3A%2F%2Fadd%2Fhttps%3A%2F%2Fgithub.com%2Fdavidpob99%2Fcochelinea"><img src="https://img.shields.io/badge/Android-Obtainium-6750A4?style=for-the-badge&logo=android&logoColor=white" alt="Añadir a Obtainium"></a>
  <a href="https://github.com/davidpob99/cochelinea/releases/latest"><img src="https://img.shields.io/badge/iOS-AltStore-000000?style=for-the-badge&logo=apple&logoColor=white" alt="Descargar para iOS (AltStore)"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/Licencia-GPL--3.0-blue?style=for-the-badge" alt="Licencia GPL-3.0"></a>
</p>

App no oficial para consultar el transporte metropolitano de Castilla y León y los autobuses urbanos de Valladolid (AUVASA), Burgos, Aranda de Duero, Salamanca, León y Palencia, los trenes de Cercanías, Proximidad, Regional y Avant (Renfe) y las bicis públicas de Valladolid (BIKI): mapa de paradas, próximas salidas en tiempo real u horario programado, líneas, favoritos, afectaciones del servicio y el código QR de tu tarjeta de transporte.

Disponible para Android, iOS y web. En español e inglés.

## Funciones

- **Mapa:** paradas de la zona visible, con botón para centrar el mapa en tu ubicación y filtro de buses, trenes y bicis.
- **Tiempo real:** búsqueda de líneas y paradas, y próximas salidas de tus paradas favoritas, que puedes ordenar manteniéndolas pulsadas y arrastrándolas. Si no hay estimaciones en tiempo real, se muestra el horario programado.
- **Bicis:** bicis mecánicas, eléctricas y huecos libres de cada estación de BIKI, en el mapa y en favoritos.
- **Cómo llegar:** rutas en autobús y tren entre dos direcciones, paradas o puntos del mapa, combinando transporte metropolitano, urbano y ferroviario, con transbordos, tramos a pie y las bicis de BIKI. Permite guardar sitios favoritos, como casa o trabajo. Se calculan en el dispositivo con el horario programado.
- **Líneas:** búsqueda y filtro por provincia y operador, con el recorrido, las paradas y el trazado de cada línea.
- **Tarjeta:** muestra el número de tu tarjeta de transporte como código QR.
- **Alertas:** líneas con el servicio suspendido, desvíos y paradas suprimidas de AUVASA, y avisos de Cercanías.

## Instalación

### Android

Instálala desde [Google Play](https://play.google.com/store/apps/details?id=es.davidpob99.cochelinea). Requiere Android 7.0 o superior.

Si prefieres no usar Google Play, [Obtainium](https://obtainium.imranr.dev) la instala desde las versiones de GitHub y te avisa cuando hay una nueva:

1. Instala Obtainium en tu móvil.
2. Abre [este enlace](https://apps.obtainium.imranr.dev/redirect?r=obtainium%3A%2F%2Fadd%2Fhttps%3A%2F%2Fgithub.com%2Fdavidpob99%2Fcochelinea) desde el móvil, o añade `https://github.com/davidpob99/cochelinea` en Obtainium.
3. Pulsa *Añadir* y después *Instalar*.

También puedes descargar el archivo `.apk` de la [última versión](https://github.com/davidpob99/cochelinea/releases/latest), pero así no se actualiza sola.

### Navegador

Abre [cochedelinea.es](https://cochedelinea.es/) y añádela a la pantalla de inicio para usarla como una app:

- **iPhone (Safari):** *Compartir → Añadir a pantalla de inicio*.
- **Android (Chrome):** *Menú ⋮ → Añadir a pantalla de inicio* o *Instalar aplicación*.
- **Ordenador:** funciona en cualquier navegador moderno. En Chrome y Edge puedes instalarla desde el icono de la barra de direcciones.

### iOS

**Se recomienda usar la web app**: se instala en segundos, se actualiza sola y no necesita ordenador ni Apple ID.

1. Abre [cochedelinea.es](https://cochedelinea.es/) en **Safari**.
2. Pulsa el botón *Compartir* (el cuadrado con una flecha hacia arriba).
3. Desliza hacia abajo y pulsa *Añadir a pantalla de inicio*.
4. Pulsa *Añadir*. El icono de Coche de Línea aparecerá en tu pantalla de inicio y se abrirá a pantalla completa, como una app.

Si prefieres la app nativa, puedes instalarla con [AltStore](https://altstore.io):

1. Instala AltStore en tu iPhone siguiendo [su guía](https://faq.altstore.io). Necesitas un ordenador con AltServer.
2. Descarga el archivo `.ipa` de la [última versión](https://github.com/davidpob99/cochelinea/releases/latest) desde el iPhone.
3. Ábrelo con AltStore (*Compartir → AltStore*) o, desde AltStore, ve a *Mis apps → +* y selecciona el archivo.

Requiere iOS 15.5 o superior. Con un Apple ID gratuito, AltStore tiene que renovar la firma de la app cada 7 días y no se actualiza sola.


## Desarrollo

Requisitos: Flutter estable (el CI usa la 3.50.1) y Dart 3.14 o superior.

```sh
flutter pub get
flutter run
```

Compilación:

```sh
flutter build apk --release   # Android (requiere Android 7.0 o superior)
flutter build ipa             # iOS (requiere iOS 15.5 o superior)
flutter build web --release   # Web
```

Horarios de Buscyl para «Cómo llegar» (su API solo los da por línea y día, hasta 30 días). [buscyl.yml](.github/workflows/buscyl.yml) los actualiza cada semana. También se puede hacer en local:

```sh
tool/publish_buscyl.sh                # recoge lo que falta y lo publica en la rama data
tool/publish_buscyl.sh --no-collect   # vuelve a publicar lo ya recogido
```

Comprobaciones:

```sh
flutter analyze
flutter test
```

### Estructura

- `lib/api.dart`: lo que usan las pantallas. Une los datos de todas las fuentes.
- `lib/models.dart`: modelos (líneas, paradas, salidas, avisos…).
- `lib/sources/`: fuentes de datos. `source.dart` define las interfaces y la lista de fuentes; `buscyl_source.dart` es Buscyl, y `gtfs_*.dart` sirve para cualquier operador con GTFS, como AUVASA. `burgos_source.dart` y `salamanca_source.dart` le añaden el tiempo real de Burgos y Salamanca, y `renfe_source.dart` filtra los avisos de Renfe. `biki_source.dart` son las bicis de BIKI.
- `lib/buscyl.dart`: cliente HTTP de la API de Buscyl.
- `lib/catalog.dart`: catálogo de operadores, líneas, trayectos y paradas de cada fuente, guardado en local y actualizado cuando cambia su versión.
- `lib/planner/`: «Cómo llegar». `planner.dart` calcula las rutas y `addresses.dart` busca direcciones en CartoCiudad.
- `lib/*_screen.dart`: pantallas de la app.
- `lib/i18n.dart`: traducciones (el texto en inglés es la clave).
- `lib/store/`: almacenamiento del catálogo en móvil y web.
- `tool/build_gtfs.dart`: convierte un GTFS en los archivos que descarga la app. `tool/build_renfe.dart` lo usa para los trenes de Renfe.
- `tool/alsa.dart`: líneas urbanas de León y Palencia que se sacan del GTFS nacional de ALSA.
- `worker/`: proxy de Cloudflare para el tiempo real de AUVASA, Burgos, Salamanca y Renfe en la web, y para descargar el GTFS de Burgos desde GitHub Actions.

### Datos de AUVASA

- **Líneas, paradas y horarios:** el workflow `.github/workflows/gtfs.yml` convierte cada día el GTFS oficial y lo publica en la rama `data`. Solo se programa desde la rama por defecto del repositorio.
- **Tiempo real y avisos:** Android e iOS leen directamente el GTFS-RT de AUVASA. La web usa el proxy, porque AUVASA no ofrece HTTPS ni CORS. Para desplegarlo: `cd worker && npx wrangler deploy`.

### Datos de Burgos

- **Líneas, paradas y horarios:** igual que AUVASA, desde el [GTFS del Ayuntamiento](https://www.aytoburgos.es/GTFS/Google_transit.zip). El workflow lo descarga a través del proxy, porque el servidor municipal no responde a GitHub Actions. Por lo mismo, el proxy se ejecuta siempre cerca de España (`placement` en `worker/wrangler.toml`). Si la conversión de un operador falla (por ejemplo, porque su horario ha caducado), el workflow conserva sus últimos datos, publica el resto y termina en error.
- **Tiempo real:** no hay GTFS-RT. Se usa la consulta de la [web municipal](https://movilidad.aytoburgos.es/rutas-en-directo), que no está documentada y puede cambiar sin aviso; si falla, se muestra el horario. La web usa el proxy, porque la consulta no admite CORS.
- **Avisos:** no se publican.

### Datos de Aranda de Duero

- **Líneas, paradas y horarios:** igual que AUVASA, desde la última versión del [GTFS del Ayuntamiento](https://arandadeduero.github.io/gtfs-busurbano/). No hay servicio los domingos ni la mayoría de los festivos.
- **Tiempo real y avisos:** no se publican. Se muestra el horario.

### Datos de Salamanca

- **Líneas, paradas y horarios:** igual que AUVASA, desde el [Punto de Acceso Nacional](https://nap.transportes.gob.es/) (NAP, fichero 1598). El workflow necesita una clave de su API en el secreto `NAP_API_KEY`. El GTFS trae una ruta por cada variante de una línea y repite los viajes cada día: `build_gtfs.dart` une las variantes y, con `--merge-days`, los viajes.
- **Tiempo real:** no hay GTFS-RT. Se usa la consulta de la [web de Salamanca de Transportes](https://salamancadetransportes.com/tiempos-de-llegada), que no está documentada y puede cambiar sin aviso; si falla, se muestra el horario. No sigue todos los buses: los que faltan salen con su hora programada. La web usa el proxy, porque la consulta no admite CORS.
- **Avisos:** no se publican.

### Datos de León y Palencia

- **Líneas, paradas y horarios:** igual que Salamanca, desde el NAP (fichero 1133), con la misma clave. Es el GTFS de todos los servicios de ALSA: con `--alsa`, `build_gtfs.dart` toma solo las líneas urbanas de `tool/alsa.dart`. Las metropolitanas (M1, M2…) ya están en Buscyl. Esa lista también limpia los nombres, une la ida y la vuelta de Palencia y separa los sentidos que el GTFS mezcla en León. Si ALSA cambia el identificador de una línea, la conversión falla y hay que actualizar la lista.
- **Caducidad:** el fichero solo trae horarios para unos 30 días.
- **Trazados y números de parada:** no se publican. El mapa une las paradas con rectas.
- **Tiempo real y avisos:** no se publican. Se muestra el horario.

### Datos de Renfe

- **Líneas, estaciones y horarios:** el mismo workflow los obtiene de los dos GTFS de [Renfe Data](https://data.renfe.com/) (Cercanías, y alta velocidad, larga y media distancia). `tool/build_renfe.dart` se queda con los trenes de Cercanías, Proximidad, Regional y Avant que paran en Castilla y León.
- **Líneas de Regional, Proximidad y Avant:** Renfe no les da número ni nombre, así que hay una por cada par de estaciones extremas. No tienen trazado: se dibujan de estación a estación.
- **Proximidad:** el GTFS la publica como «Regional». Se distingue por el final de su `route_id` (`VRN`), que no está documentado y puede cambiar.
- **Tiempo real:** GTFS-RT de Renfe, sin orden de parada ni fecha. En el de media distancia la hora prevista no es fiable, así que se usa el retraso. La web usa el proxy, porque no admite CORS.
- **Avisos:** Renfe solo publica los de Cercanías.

### Datos de BIKI

- **Estaciones, bicis y huecos:** la app lee directamente el [GBFS 3.0](https://valladolid.publicbikesystem.net/customer/gbfs/v3.0/gbfs.json) de BIKI, también en la web, porque admite CORS. No pasa por el workflow ni por el proxy.

### Añadir otro operador

Para añadir otro operador con GTFS, define su `GtfsFeed`, inclúyelo en `Sources.all` y añade su conversión al workflow. Un servicio sin líneas ni horarios, como las bicis, implementa `DataSource`.

Para probar con datos locales:

```sh
dart run tool/build_gtfs.dart http://212.170.201.204:50080/GTFSRTapi/api/GTFSFile web/gtfs/auvasa auvasa 47
dart run tool/build_gtfs.dart https://www.aytoburgos.es/GTFS/Google_transit.zip web/gtfs/burgos burgos 9
dart run tool/build_gtfs.dart https://github.com/arandadeduero/gtfs-busurbano/releases/latest/download/latest.zip web/gtfs/aranda aranda 9
# Salamanca: con una clave del NAP. El primer comando devuelve el enlace de descarga del zip.
curl -H "ApiKey: $NAP_API_KEY" https://nap.transportes.gob.es/api/Fichero/downloadLink/1598
dart run tool/build_gtfs.dart salamanca.zip web/gtfs/salamanca salamanca 37 --merge-days
# León y Palencia: igual, con el fichero 1133.
dart run tool/build_gtfs.dart alsa.zip web/gtfs/leon leon 24 --merge-days --alsa
dart run tool/build_gtfs.dart alsa.zip web/gtfs/palencia palencia 34 --merge-days --alsa
dart run tool/build_renfe.dart web/gtfs/renfe
flutter run -d web-server --web-port 5050 --dart-define=GTFS_BASE=http://localhost:5050/gtfs
```

## Problemas y sugerencias

Abre una [incidencia en GitHub](https://github.com/davidpob99/cochelinea/issues).

## Privacidad

La app no tiene cuentas, publicidad ni cookies de seguimiento. La versión web cuenta las visitas de forma agregada. Consulta la [política de privacidad](PRIVACY.md).

## Agradecimientos

- **Datos de transporte:** líneas, paradas, horarios y tiempos de paso proceden de los servicios públicos de la [Junta de Castilla y León](https://www.jcyl.es) (Buscyl).
- **Autobuses urbanos de Valladolid:** Fuente: [AUVASA](https://www.auvasa.es/empresa/datos-abiertos/). Datos adaptados, con licencia [CC BY 3.0 ES](https://creativecommons.org/licenses/by/3.0/es/).
- **Autobuses urbanos de Burgos:** Fuente: [Ayuntamiento de Burgos](https://movilidad.aytoburgos.es/). Datos adaptados.
- **Autobuses urbanos de Aranda de Duero:** Fuente: [Ayuntamiento de Aranda de Duero](https://arandadeduero.github.io/gtfs-busurbano/). Datos adaptados, con licencia [EUPL 1.2](https://eupl.eu/1.2/es/).
- **Autobuses urbanos de Salamanca:** Fuentes: MITRAMS ([Punto de Acceso Nacional](https://nap.transportes.gob.es/)), con su [licencia de datos abiertos](https://nap.transportes.gob.es/licencia-datos), y [Salamanca de Transportes](https://salamancadetransportes.com/). Datos adaptados. [Powered by MITRAMS](https://www.transportes.gob.es//).
- **Autobuses urbanos de León y Palencia:** Fuentes: MITRAMS ([Punto de Acceso Nacional](https://nap.transportes.gob.es/)), con su [licencia de datos abiertos](https://nap.transportes.gob.es/licencia-datos), y [ALSA](https://www.alsa.es/) (ALESA y PALBUS). Datos adaptados. [Powered by MITRAMS](https://www.transportes.gob.es//).
- **Trenes:** Fuente: [Renfe Operadora](https://data.renfe.com/). Datos adaptados, con licencia [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
- **Bicis públicas de Valladolid:** Fuente: [BIKI](https://www.auvasa.es/biki/) (AUVASA). Datos adaptados, con licencia [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
- **Direcciones:** CartoCiudad [CC-BY 4.0](https://creativecommons.org/licenses/by/4.0/) [scne.es](https://www.scne.es), del Instituto Geográfico Nacional.
- **Mapa:** estilo y teselas de [OpenFreeMap](https://openfreemap.org), con datos © colaboradores de [OpenStreetMap](https://www.openstreetmap.org/copyright).
- **Diseño:** la interfaz está inspirada en la app de TMB (Transports Metropolitans de Barcelona).

Este proyecto no tiene relación con ninguna de estas entidades.

## Licencia

[GNU General Public License v3.0](LICENSE).
