import 'package:material_ui/material_ui.dart';

import 'data_sources_screen.dart';
import 'i18n.dart';
import 'widgets.dart';

const _repo = 'https://github.com/davidpob99/cochelinea';
const _privacy = 'https://davidpob99.github.io/cochelinea/privacy.html';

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
                Text(
                  t(
                    'Unofficial app. It does not represent the Junta de Castilla y León, AUVASA, Burgos City Council or any other public entity.',
                  ),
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
