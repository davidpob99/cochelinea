import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'i18n.dart';
import 'models.dart';

/// Company that runs a line, with the ways to contact it.
void showOperatorSheet(BuildContext context, Operator operator) {
  final Operator(:phone, :url, :bookingUrl) = operator;
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (_) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(operator.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
              subtitle: operator.group == null ? null : Text(operator.group!),
            ),
            if (phone != null)
              _ContactTile(Icons.phone_outlined, t('Phone'), _spaced(phone), Uri(scheme: 'tel', path: phone)),
            if (url != null) _ContactTile(Icons.language, t('Website'), _host(url), Uri.parse(url)),
            if (bookingUrl != null)
              _ContactTile(Icons.confirmation_number_outlined, t('Book'), _host(bookingUrl), Uri.parse(bookingUrl)),
            const SizedBox(height: 16),
          ],
        ),
      ),
    ),
  );
}

/// "983308088" is "983 308 088".
String _spaced(String phone) =>
    phone.replaceFirstMapped(RegExp(r'^(\d{3})(\d{3})(\d{3})$'), (m) => '${m[1]} ${m[2]} ${m[3]}');

String _host(String url) => Uri.parse(url).host.replaceFirst('www.', '');

class _ContactTile extends StatelessWidget {
  final IconData icon;
  final String label, value;
  final Uri uri;
  const _ContactTile(this.icon, this.label, this.value, this.uri);

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon),
    title: Text(value),
    subtitle: Text(label),
    trailing: uri.scheme == 'tel' ? null : const Icon(Icons.open_in_new, size: 18),
    onTap: () => launchUrl(uri, mode: LaunchMode.externalApplication),
  );
}
