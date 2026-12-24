import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'i18n.dart';
import 'widgets.dart';

const _repo = 'https://github.com/davidpob99/cochelinea';
const _source = 'https://www.buscyl.es/';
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
      builder: (_, code, _) => ListView(
        children: [
          SectionHeader(t('Language')),
          Container(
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
                    'Unofficial app. It does not represent the Junta de Castilla y León or any other government entity. Data source: Buscyl, the official website of the Junta de Castilla y León (www.buscyl.es).',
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
          Container(
            color: Colors.white,
            child: Column(
              children: [
                _link(Icons.account_balance_outlined, t('Official data source: Buscyl'), _source),
                _link(Icons.code, t('Source code'), _repo),
                _link(Icons.bug_report_outlined, t('Report a problem'), '$_repo/issues'),
                _link(Icons.privacy_tip_outlined, t('Privacy policy'), _privacy),
                _link(Icons.gavel, t('License: GPL-3.0'), '$_repo/blob/HEAD/LICENSE'),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _link(IconData icon, String label, String url) => ListTile(
    leading: Icon(icon),
    title: Text(label),
    trailing: const Icon(Icons.open_in_new, size: 18),
    onTap: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
  );
}
