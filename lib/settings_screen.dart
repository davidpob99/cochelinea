import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'data_sources_screen.dart';
import 'i18n.dart';
import 'widgets.dart';

const _repo = 'https://github.com/davidpob99/cochelinea';
const _privacy = 'https://cochedelinea.es/privacy.html';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.white,
      centerTitle: true,
      title: Text(t('Settings')),
    ),
    body: ValueListenableBuilder(
      valueListenable: lang,
      builder: (context, code, _) => ListView(
        children: [
          SectionHeader(t('Language')),
          Material(
            color: Colors.white,
            child: RadioGroup<String>(
              groupValue: code,
              onChanged: (v) => setLang(v!),
              child: const Column(
                children: [
                  RadioListTile(value: 'es', title: Text('Español')),
                  RadioListTile(value: 'en', title: Text('English')),
                ],
              ),
            ),
          ),
          SectionHeader(t('About')),
          Container(
            color: Colors.white,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _AppInfo(),
                const SizedBox(height: 20),
                Text(
                  t(
                    'Coche de Línea helps you get around Castilla y León by public transport: check stops, next departures, lines and alerts, and find out how to get to your destination from your phone.',
                  ),
                ),
                const SizedBox(height: 12),
                Text(t('It includes:')),
                for (final network in const [
                  'Intercity and metropolitan transport of Castilla y León',
                  'City buses of Valladolid, Burgos, Aranda de Duero, Salamanca, León, Palencia, Ávila, Soria and Segovia',
                  'Cercanías, Proximidad, Regional and Avant trains (Renfe)',
                  'Public bikes of Valladolid (BIKI)',
                ])
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [const Text('•  '), Expanded(child: Text(t(network)))],
                    ),
                  ),
                const SizedBox(height: 12),
                Text(
                  t('Unofficial app. It does not represent any public entity.'),
                ),
                const SizedBox(height: 12),
                Text(
                  '© 2026 David Población Criado. ${t('Free software under the GPL-3.0 license, without any warranty.')}',
                  style: const TextStyle(color: Colors.black54),
                ),
              ],
            ),
          ),
          Material(
            color: Colors.white,
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.storage_outlined),
                  title: Text(t('Data sources')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const DataSourcesScreen())),
                ),
                LinkTile(Icons.code, t('Source code'), _repo),
                LinkTile(Icons.bug_report_outlined, t('Report a problem'), '$_repo/issues'),
                LinkTile(Icons.privacy_tip_outlined, t('Privacy policy'), _privacy),
                LinkTile(Icons.gavel, t('License: GPL-3.0'), '$_repo/blob/HEAD/LICENSE'),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// The icon, name and version of the app. A tap on the version copies it, to report problems.
class _AppInfo extends StatelessWidget {
  const _AppInfo();

  static final _info = PackageInfo.fromPlatform();

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Image.asset('web/icons/Icon-192.png', width: 64, height: 64, excludeFromSemantics: true),
        ),
        const SizedBox(height: 12),
        const Text('Coche de Línea', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
        FutureBuilder(
          future: _info,
          builder: (context, snapshot) {
            final version = snapshot.data?.version;
            return TextButton(
              onPressed: version == null
                  ? null
                  : () async {
                      await Clipboard.setData(ClipboardData(text: version));
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t('Version copied'))));
                    },
              style: TextButton.styleFrom(foregroundColor: Colors.black54),
              child: Text(version == null ? '' : '${t('Version')} $version'),
            );
          },
        ),
      ],
    ),
  );
}
