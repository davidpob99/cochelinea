# Política de privacidad de Coche de Línea

Última actualización: 2 de enero de 2027

Coche de Línea es una app no oficial y de código abierto para consultar horarios y tiempos de paso del transporte metropolitano de Castilla y León y de los autobuses urbanos de Valladolid (AUVASA), Burgos, Aranda de Duero, Salamanca, León, Palencia, Ávila, Soria y Segovia, los trenes de Renfe y las bicis públicas de Valladolid (BIKI). Esta política explica qué datos usa la app y qué hace con ellos.

## Resumen

- No hay cuentas de usuario ni registro.
- No hay perfiles de usuario, y el desarrollador solo ve estadísticas agregadas de visitas a la web.
- No hay publicidad ni rastreadores. La versión web cuenta las visitas sin cookies; las apps de Android e iOS no llevan analítica.
- Lo que guardas en la app se queda en tu dispositivo.

## Datos guardados en tu dispositivo

La app guarda solo en el almacenamiento local de tu dispositivo (o del navegador, en la versión web):

- Tus paradas y líneas favoritas.
- Los sitios favoritos que guardes en «Cómo llegar», como casa o trabajo: su nombre y su posición.
- El idioma elegido.
- Si quieres ver los buses, los trenes y las bicis en el mapa.
- El nombre y el número de tu tarjeta de transporte, si decides añadirla, para mostrar su código QR.
- Una copia del catálogo de líneas y paradas y de los horarios, para que la app cargue más rápido y pueda calcular rutas.
- La última versión nueva de la que te ha avisado la app, para no repetir el aviso (solo en iOS).

Estos datos no salen de tu dispositivo. Se borran al desinstalar la app o al borrar los datos del navegador. Puedes eliminar la tarjeta en cualquier momento desde la propia app.

## Ubicación

La app accede a tu ubicación para centrar el mapa en ella, al abrirlo o al pulsar el botón de localización, y para calcular cómo llegar cuando eliges «Mi ubicación» como origen o destino. Las rutas se calculan en tu dispositivo y tu ubicación no se envía a nadie; lo que escribes para buscar un origen o un destino sí se envía al Instituto Geográfico Nacional, como se explica más abajo. La primera vez te pedirá permiso. La ubicación se procesa en el dispositivo: no se guarda ni se envía al desarrollador ni a terceros. Puedes negar o retirar el permiso en los ajustes del sistema; la app sigue funcionando sin él.

## Servicios de terceros

Para mostrar información, la app se conecta directamente a estos servicios:

- **Junta de Castilla y León (buscyl.es):** líneas, paradas, horarios y tiempos de paso. Se envía el identificador de la parada o la línea que consultas y, al abrir una ruta, el de las líneas que usa.
- **OpenFreeMap (openfreemap.org):** estilo y teselas del mapa de la zona que estás viendo.
- **AUVASA (auvasa.es):** tiempos de paso y avisos de los autobuses urbanos de Valladolid. No se envía qué parada o línea consultas. En las apps de Android e iOS la conexión es directa y sin cifrar, porque AUVASA no ofrece otra; en la versión web pasa por Cloudflare.
- **Ayuntamiento de Burgos (aytoburgos.es):** tiempos de paso de los autobuses urbanos de Burgos. Se envía el número de la parada que consultas. En las apps de Android e iOS la conexión es directa; en la versión web pasa por Cloudflare.
- **Salamanca de Transportes (salamancadetransportes.com):** tiempos de paso de los autobuses urbanos de Salamanca. Se envía el número de la parada que consultas. En las apps de Android e iOS la conexión es directa; en la versión web pasa por Cloudflare.
- **PALBUS (palbus.es):** tiempos de paso de los autobuses urbanos de Palencia. Se envía el número de la parada que consultas. En las apps de Android e iOS la conexión es directa; en la versión web pasa por Cloudflare.
- **Avanza (avanzagrupo.com):** tiempos de paso de los autobuses urbanos de Ávila, Soria y Segovia. Se envía el número de la parada que consultas. En las apps de Android e iOS la conexión es directa; en la versión web pasa por Cloudflare.
- **Renfe (renfe.com):** retrasos y avisos de los trenes. No se envía qué estación o línea consultas. En las apps de Android e iOS la conexión es directa; en la versión web pasa por Cloudflare.
- **BIKI (publicbikesystem.net):** bicis y huecos libres de las estaciones de Valladolid. No se envía qué estación consultas.
- **CartoCiudad, del Instituto Geográfico Nacional (cartociudad.es):** búsqueda de direcciones en «Cómo llegar». Se envía el texto que escribes en el buscador de origen y destino a partir de cuatro letras, también si es para guardar un sitio, y la dirección que eliges si hay que situarla. No se envía tu ubicación.
- **Cloudflare (workers.dev):** solo en la versión web, un servidor intermedio propio reenvía los datos en tiempo real de AUVASA, del Ayuntamiento de Burgos, de Salamanca de Transportes, de PALBUS, de Avanza y de Renfe. Recibe el número de la parada que consultas y lo reenvía al servicio de su ciudad; a AUVASA y a Renfe no se les envía ninguna. No guarda registros ni transmite datos tuyos a ninguno de ellos.
- **GitHub (github.com, githubusercontent.com):** aloja la versión web de la app y, en todas las versiones, las líneas, paradas, horarios y trazados de AUVASA, de los autobuses de Burgos, Aranda de Duero, Salamanca, León (sin trazados), Palencia, Ávila, Soria y Segovia y de los trenes de Renfe, y los horarios de Buscyl con los que se calculan las rutas. Al abrir una línea de AUVASA, de Burgos, de Aranda de Duero, de Salamanca, de Palencia, de Ávila, de Soria, de Segovia o de Cercanías, o una ruta que la use, se descarga su trazado.
- **API de GitHub (api.github.com):** solo en iOS, al abrir la app se consulta cuál es la última versión publicada para avisarte si hay una nueva.

Como en cualquier conexión a internet, estos servicios reciben tu dirección IP y datos técnicos de la petición. La app no les envía tu nombre, tu tarjeta ni tu ubicación. Su tratamiento se rige por sus propias políticas de privacidad.

## Estadísticas de la versión web

Solo si abres la app desde el navegador, se usa Cloudflare Web Analytics para saber cuánto se usa la web.

- **Qué se mide:** visitas, página de procedencia, país, navegador, sistema operativo, tipo de dispositivo y tiempos de carga. El desarrollador solo ve los totales.
- **Qué no se envía:** tus favoritos, tu tarjeta de transporte ni tu ubicación.
- **Cookies:** no usa cookies ni guarda nada en tu dispositivo.

Al conectarse, Cloudflare recibe tu dirección IP. Puedes impedirlo con un bloqueador de contenido; la app sigue funcionando igual. Más información en la [política de privacidad de Cloudflare](https://www.cloudflare.com/privacypolicy/).

## Menores

La app no está dirigida específicamente a menores.

## Cambios

Si esta política cambia, la nueva versión se publicará en este mismo documento con la fecha actualizada.

## Contacto

Para cualquier duda sobre privacidad, abre una incidencia en [github.com/davidpob99/cochelinea/issues](https://github.com/davidpob99/cochelinea/issues).
