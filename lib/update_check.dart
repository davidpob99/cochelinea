import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'i18n.dart';
import 'widgets.dart';

const _latest = 'https://api.github.com/repos/davidpob99/cochelinea/releases/latest';
const _key = 'update_notified';

/// Stores that already tell the user about updates: Google Play and Obtainium (any flavor).
bool storeNotifies(String? installer) =>
    installer != null && (installer == 'com.android.vending' || installer.startsWith('dev.imranr.obtainium'));

List<int>? _numbers(String version) => RegExp(r'^v?\d+(\.\d+)*$').hasMatch(version)
    ? [for (final n in version.replaceFirst('v', '').split('.')) int.parse(n)]
    : null;

bool isNewer(String tag, String current) {
  final a = _numbers(tag), b = _numbers(current);
  if (a == null || b == null) return false;
  for (var i = 0; i < a.length || i < b.length; i++) {
    final x = i < a.length ? a[i] : 0, y = i < b.length ? b[i] : 0;
    if (x != y) return x > y;
  }
  return false;
}

/// The GitHub release, if it is newer than [current] and has a file for this platform.
({String tag, String url})? updateFrom(Map release, String current, String extension) {
  final String tag = release['tag_name'];
  final hasFile = (release['assets'] as List).any((a) => (a['name'] as String).endsWith(extension));
  return hasFile && isNewer(tag, current) ? (tag: tag, url: release['html_url']) : null;
}

/// Tells the user about a new version, once per version. Fails silently: the next launch tries again.
Future<void> checkForUpdate(BuildContext context) async {
  if (kIsWeb) return;
  final extension = switch (defaultTargetPlatform) {
    TargetPlatform.android => '.apk',
    TargetPlatform.iOS => '.ipa',
    _ => null,
  };
  if (extension == null) return;
  try {
    final info = await PackageInfo.fromPlatform();
    if (defaultTargetPlatform == TargetPlatform.android && storeNotifies(info.installerStore)) return;
    final res = await http.get(Uri.parse(_latest)).timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) return;
    final update = updateFrom(jsonDecode(utf8.decode(res.bodyBytes)), info.version, extension);
    if (update == null) return;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(_key) == update.tag || !context.mounted) return;
    await prefs.setString(_key, update.tag);
    if (!context.mounted) return;
    final ok = await showAdaptiveDialog<bool>(
      context: context,
      builder: (context) => AlertDialog.adaptive(
        backgroundColor: isIOS(context) ? null : Colors.white,
        title: Text(t('New version available')),
        content: Text('Coche de Línea ${update.tag.replaceFirst('v', '')}'),
        actions: [
          dialogAction(context, t('Not now'), () => Navigator.pop(context, false)),
          dialogAction(context, t('Update'), () => Navigator.pop(context, true), primary: true),
        ],
      ),
    );
    if (ok == true) await launchUrl(Uri.parse(update.url), mode: LaunchMode.externalApplication);
  } catch (e) {
    debugPrint('Update check failed: $e');
  }
}
