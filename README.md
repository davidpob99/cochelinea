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

App no oficial para consultar el transporte metropolitano de Castilla y León: mapa de paradas, próximas salidas en tiempo real u horario programado, líneas, favoritos, afectaciones del servicio y el código QR de tu tarjeta de transporte.

Disponible para Android, iOS y web. En español e inglés.

## Funciones

- **Mapa:** paradas de la zona visible, con botón para centrar el mapa en tu ubicación.
- **Tiempo real:** búsqueda de líneas y paradas, y próximas salidas de tus paradas favoritas. Si no hay estimaciones en tiempo real, se muestra el horario programado.
- **Líneas:** búsqueda y filtro por provincia y operador, con el recorrido, las paradas y el trazado de cada línea.
- **Tarjeta:** muestra el número de tu tarjeta de transporte como código QR.
- **Alertas:** líneas con el servicio suspendido.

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

Comprobaciones:

```sh
flutter analyze
flutter test
```

### Estructura

- `lib/buscyl.dart`: cliente HTTP de la API de Buscyl.
- `lib/catalog.dart`: catálogo de operadores, líneas, trayectos y paradas, guardado en local y actualizado cuando cambia su versión.
- `lib/api.dart`: modelos y consultas (salidas en tiempo real y horario programado).
- `lib/*_screen.dart`: pantallas de la app.
- `lib/i18n.dart`: traducciones (el texto en inglés es la clave).
- `lib/store/`: almacenamiento del catálogo en móvil y web.

## Problemas y sugerencias

Abre una [incidencia en GitHub](https://github.com/davidpob99/cochelinea/issues).

## Privacidad

La app no tiene cuentas, publicidad ni cookies de seguimiento. La versión web cuenta las visitas de forma agregada. Consulta la [política de privacidad](PRIVACY.md).

## Agradecimientos

- **Datos de transporte:** líneas, paradas, horarios y tiempos de paso proceden de los servicios públicos de la [Junta de Castilla y León](https://www.jcyl.es) (Buscyl).
- **Mapa:** estilo y teselas de [OpenFreeMap](https://openfreemap.org), con datos © colaboradores de [OpenStreetMap](https://www.openstreetmap.org/copyright).
- **Diseño:** la interfaz está inspirada en la app de TMB (Transports Metropolitans de Barcelona).

Este proyecto no tiene relación con ninguna de estas entidades.

## Licencia

[GNU General Public License v3.0](LICENSE).
