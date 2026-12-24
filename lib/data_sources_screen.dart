import 'package:material_ui/material_ui.dart';

import 'i18n.dart';
import 'theme.dart';
import 'widgets.dart';

/// Where the app's data comes from, with the credits its licenses ask for.
class DataSourcesScreen extends StatelessWidget {
  const DataSourcesScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(centerTitle: true, title: Text(t('Data sources'))),
    body: ListView(
      padding: const EdgeInsets.only(bottom: 40),
      children: [
        ..._source(
          context,
          'Buscyl',
          t(
            'Metropolitan and regional buses: lines, stops, timetables and live times. Official website of the Junta de Castilla y León.',
          ),
          [LinkTile(Icons.account_balance_outlined, t('Official website'), 'https://www.buscyl.es/')],
        ),
        ..._source(
          context,
          'AUVASA',
          t(
            'City buses of Valladolid: lines, stops, timetables, live times and alerts. Source: AUVASA. Data adapted for this app.',
          ),
          [
            LinkTile(Icons.directions_bus_outlined, t('Open data'), 'https://www.auvasa.es/empresa/datos-abiertos/'),
            LinkTile(Icons.copyright, t('License: CC BY 3.0 ES'), 'https://creativecommons.org/licenses/by/3.0/es/'),
          ],
        ),
        ..._source(
          context,
          'SMYT',
          t(
            'City buses of Burgos: lines, stops, timetables and live times. Source: Burgos City Council. Data adapted for this app.',
          ),
          [LinkTile(Icons.directions_bus_outlined, t('Official website'), 'https://movilidad.aytoburgos.es/')],
        ),
        ..._source(context, t('Map'), t('Map by OpenFreeMap, with data © OpenStreetMap contributors.'), [
          const LinkTile(Icons.map_outlined, 'OpenFreeMap', 'https://openfreemap.org'),
          const LinkTile(Icons.copyright, 'OpenStreetMap', 'https://www.openstreetmap.org/copyright'),
        ]),
      ],
    ),
  );

  List<Widget> _source(BuildContext context, String name, String description, List<Widget> links) => [
    SectionHeader(name),
    Material(
      color: context.colors.surface,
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
