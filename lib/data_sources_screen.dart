import 'package:material_ui/material_ui.dart';

import 'i18n.dart';
import 'widgets.dart';

/// Where the app's data comes from.
class DataSourcesScreen extends StatelessWidget {
  const DataSourcesScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.white,
      centerTitle: true,
      title: Text(t('Data sources')),
    ),
    body: ListView(
      padding: const EdgeInsets.only(bottom: 40),
      children: [
        ..._source(
          'Buscyl',
          t(
            'Metropolitan and regional buses: lines, stops, timetables and live times. Official website of the Junta de Castilla y León. Data adapted for this app.',
          ),
          [LinkTile(Icons.account_balance_outlined, t('Official website'), 'https://www.buscyl.es/')],
        ),
        ..._source(
          'AUVASA',
          t(
            'City buses of Valladolid: lines, stops, timetables, live times and alerts. Source: AUVASA. Data adapted for this app.',
          ),
          [LinkTile(Icons.directions_bus_outlined, t('Open data'), 'https://www.auvasa.es/empresa/datos-abiertos/')],
        ),
        ..._source(
          'SMYT',
          t(
            'City buses of Burgos: lines, stops, timetables and live times. Source: Burgos City Council. Data adapted for this app.',
          ),
          [LinkTile(Icons.directions_bus_outlined, t('Official website'), 'https://movilidad.aytoburgos.es/')],
        ),
        ..._source(
          'Bus Urbano Aranda',
          t(
            'City buses of Aranda de Duero: lines, stops and timetables. Source: Aranda de Duero City Council, EUPL 1.2 license. Data adapted for this app.',
          ),
          [LinkTile(Icons.directions_bus_outlined, t('Open data'), 'https://arandadeduero.github.io/gtfs-busurbano/')],
        ),
        ..._source(
          'Salamanca de Transportes',
          t(
            'City buses of Salamanca: lines, stops, timetables and live times. Sources: MITRAMS (National Access Point) and Salamanca de Transportes. Data adapted for this app.',
          ),
          [
            LinkTile(Icons.directions_bus_outlined, t('Official website'), 'https://salamancadetransportes.com/'),
            // The data license asks for this text and link.
            const LinkTile(Icons.account_balance_outlined, 'Powered by MITRAMS', 'https://www.transportes.gob.es//'),
          ],
        ),
        ..._source(
          'ALESA',
          t(
            'City buses of León: lines, stops and timetables. Sources: MITRAMS (National Access Point) and ALSA. Data adapted for this app.',
          ),
          [
            LinkTile(Icons.directions_bus_outlined, t('Official website'), 'https://www.alsa.es/'),
            // The data license asks for this text and link.
            const LinkTile(Icons.account_balance_outlined, 'Powered by MITRAMS', 'https://www.transportes.gob.es//'),
          ],
        ),
        ..._source(
          'PALBUS',
          t(
            'City buses of Palencia: lines, stops, timetables and live times. Sources: MITRAMS (National Access Point), ALSA and PALBUS. Data adapted for this app.',
          ),
          [
            LinkTile(Icons.directions_bus_outlined, t('Official website'), 'https://www.palbus.es/'),
            // The data license asks for this text and link.
            const LinkTile(Icons.account_balance_outlined, 'Powered by MITRAMS', 'https://www.transportes.gob.es//'),
          ],
        ),
        ..._source(
          'AvilaBus',
          t(
            'City buses of Ávila: lines, stops, timetables and live times. Sources: Avanza and MITRAMS (National Access Point). Data adapted for this app.',
          ),
          [
            LinkTile(Icons.directions_bus_outlined, t('Official website'), 'https://avila.avanzagrupo.com/'),
            // The data license asks for this text and link.
            const LinkTile(Icons.account_balance_outlined, 'Powered by MITRAMS', 'https://www.transportes.gob.es//'),
          ],
        ),
        ..._source(
          'Avanza Soria',
          t(
            'City buses of Soria: lines, stops, timetables and live times. Sources: Avanza and MITRAMS (National Access Point). Data adapted for this app.',
          ),
          [
            LinkTile(Icons.directions_bus_outlined, t('Official website'), 'https://soria.avanzagrupo.com/'),
            // The data license asks for this text and link.
            const LinkTile(Icons.account_balance_outlined, 'Powered by MITRAMS', 'https://www.transportes.gob.es//'),
          ],
        ),
        ..._source(
          'Avanza Segovia',
          t(
            'City buses of Segovia: lines, stops, timetables and live times. Sources: Avanza and MITRAMS (National Access Point). Data adapted for this app.',
          ),
          [
            LinkTile(Icons.directions_bus_outlined, t('Official website'), 'https://segovia.avanzagrupo.com/'),
            // The data license asks for this text and link.
            const LinkTile(Icons.account_balance_outlined, 'Powered by MITRAMS', 'https://www.transportes.gob.es//'),
          ],
        ),
        ..._source(
          'Renfe',
          t(
            'Cercanías, Proximidad, Regional and Avant trains that stop in Castilla y León: lines, stations, timetables, live times and alerts. Source: Renfe Operadora, CC BY 4.0. Data adapted for this app.',
          ),
          [LinkTile(Icons.train_outlined, t('Open data'), 'https://data.renfe.com/')],
        ),
        ..._source(
          'BIKI',
          t(
            'Public bikes of Valladolid: stations, bikes and free docks in real time. Source: BIKI (AUVASA). Data adapted for this app.',
          ),
          [LinkTile(Icons.directions_bike, t('Official website'), 'https://www.auvasa.es/biki/')],
        ),
        ..._source(
          'CartoCiudad',
          t('Search for addresses in Directions: CartoCiudad CC-BY 4.0 scne.es (Instituto Geográfico Nacional).'),
          [LinkTile(Icons.location_on_outlined, t('Official website'), 'https://www.cartociudad.es/')],
        ),
        ..._source(t('Map'), t('Map by OpenFreeMap, with data © OpenStreetMap contributors.'), [
          const LinkTile(Icons.map_outlined, 'OpenFreeMap', 'https://openfreemap.org'),
          const LinkTile(Icons.copyright, 'OpenStreetMap', 'https://www.openstreetmap.org/copyright'),
        ]),
      ],
    ),
  );

  List<Widget> _source(String name, String description, List<Widget> links) => [
    SectionHeader(name),
    Material(
      color: Colors.white,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 8), child: Text(description)),
          ...links,
        ],
      ),
    ),
  ];
}
