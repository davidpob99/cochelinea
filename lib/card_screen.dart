import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'i18n.dart';
import 'theme.dart';
import 'widgets.dart';

class CardScreen extends StatefulWidget {
  const CardScreen({super.key});

  @override
  State<CardScreen> createState() => _CardScreenState();
}

class _CardScreenState extends State<CardScreen> {
  String? _name, _number;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then(
      (p) => setState(() {
        _name = p.getString('card_name');
        _number = p.getString('card_number');
      }),
    );
  }

  Future<void> _save(String? name, String? number) async {
    final p = await SharedPreferences.getInstance();
    for (final (k, v) in [('card_name', name), ('card_number', number)]) {
      v == null ? await p.remove(k) : await p.setString(k, v);
    }
    setState(() {
      _name = name;
      _number = number;
    });
  }

  Future<void> _edit() async {
    final name = TextEditingController(text: _name), number = TextEditingController(text: _number);
    final ok = await showAdaptiveDialog<bool>(
      context: context,
      builder: (context) => AlertDialog.adaptive(
        title: Text(t('Transport card')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            adaptiveField(context, name, t('Name'), autofocus: true),
            adaptiveField(context, number, t('Card number'), keyboardType: TextInputType.number),
          ],
        ),
        actions: [
          dialogAction(context, t('Cancel'), () => Navigator.pop(context, false)),
          dialogAction(context, t('Save'), () => Navigator.pop(context, true), primary: true),
        ],
      ),
    );
    final digits = number.text.replaceAll(RegExp(r'\D'), '');
    if (ok == true && digits.isNotEmpty) _save(name.text.trim(), digits);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppHeader(
      action: _number == null
          ? null
          : MoreButton([
              (label: t('Edit'), destructive: false, onTap: _edit),
              (label: t('Remove'), destructive: true, onTap: () => _save(null, null)),
            ]),
    ),
    body: ListView(
      padding: const EdgeInsets.only(bottom: 120),
      children: [
        SectionHeader(t('My card')),
        Container(
          color: context.colors.surface,
          padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 24),
          child: _number == null
              ? Column(
                  children: [
                    Icon(Icons.credit_card, size: 88, color: context.colors.onSurfaceVariant),
                    const SizedBox(height: 16),
                    Text(t('Add your transport card to show its QR code.'), textAlign: TextAlign.center),
                    const SizedBox(height: 24),
                    FilledButton.icon(onPressed: _edit, icon: const Icon(Icons.add), label: Text(t('Add card'))),
                  ],
                )
              : Column(
                  children: [
                    if (_name?.isNotEmpty ?? false)
                      Text(_name!, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 24),
                    QrImageView(data: _number!, size: 260, backgroundColor: Colors.white),
                    const SizedBox(height: 16),
                    Text(_number!, style: const TextStyle(fontSize: 20, letterSpacing: 2)),
                    const SizedBox(height: 16),
                    Text(
                      t('This QR does not replace the official app.'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: context.colors.onSurfaceVariant),
                    ),
                  ],
                ),
        ),
      ],
    ),
  );
}
