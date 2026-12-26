import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'favorites.dart';
import 'i18n.dart';
import 'settings_screen.dart';

const accent = Color(0xFF4B0D1A); // CyL maroon
const bg = Color(0xFFF2F3F7);

class LineBadge extends StatelessWidget {
  final String code;
  final Color color;
  final double size;
  const LineBadge(this.code, this.color, {super.key, this.size = 44});

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    child: Padding(
      padding: const EdgeInsets.all(4),
      child: FittedBox(
        child: Text(
          code,
          style: TextStyle(color: Colors.white, fontSize: size * 0.36),
        ),
      ),
    ),
  );
}

class SectionHeader extends StatelessWidget {
  final String text;
  const SectionHeader(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
    child: Text(
      text.toUpperCase(),
      style: const TextStyle(fontWeight: FontWeight.w600, letterSpacing: 0.5, color: Colors.black87),
    ),
  );
}

class AppHeader extends StatelessWidget implements PreferredSizeWidget {
  final Widget? action;
  const AppHeader({super.key, this.action});

  @override
  Size get preferredSize => const Size.fromHeight(64);

  @override
  Widget build(BuildContext context) => AppBar(
    backgroundColor: Colors.white,
    surfaceTintColor: Colors.white,
    centerTitle: true,
    elevation: 2,
    shadowColor: Colors.black26,
    title: Image.asset('assets/logo.png', height: 36, color: accent, semanticLabel: 'Coche de Línea'),
    leading: const SettingsButton(),
    actions: [?action],
  );
}

class FavoriteStar extends StatelessWidget {
  final String id, name;
  final String? code;
  const FavoriteStar(this.id, this.name, this.code, {super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Favorites.instance,
    builder: (_, _) {
      final fav = Favorites.instance.has(id);
      return IconButton(
        icon: Icon(fav ? Icons.star : Icons.star_border, color: accent),
        onPressed: () => Favorites.instance.toggle(id, name, code),
      );
    },
  );
}

class FavoriteLineStar extends StatelessWidget {
  final Line line;
  const FavoriteLineStar(this.line, {super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Favorites.instance,
    builder: (_, _) {
      final fav = Favorites.instance.hasLine(line.id);
      return IconButton(
        icon: Icon(fav ? Icons.star : Icons.star_border, color: accent),
        onPressed: () => Favorites.instance.toggleLine(line),
      );
    },
  );
}

const provinces = [
  ('5', 'AV', 'Ávila'),
  ('9', 'BU', 'Burgos'),
  ('24', 'LE', 'León'),
  ('34', 'P', 'Palencia'),
  ('37', 'SA', 'Salamanca'),
  ('40', 'SG', 'Segovia'),
  ('42', 'SO', 'Soria'),
  ('47', 'VA', 'Valladolid'),
  ('49', 'ZA', 'Zamora'),
];

/// Favorites + one circle per province; null id = favorites.
class ProvinceCircles extends StatelessWidget {
  final String? selected;
  final ValueChanged<String?> onSelect;
  const ProvinceCircles(this.selected, this.onSelect, {super.key});

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 110,
    child: ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 0),
      children: [
        _circle(null, const Icon(Icons.star_border), 'Favorites'),
        for (final (id, abbr, name) in provinces) _circle(id, Text(abbr), name),
      ],
    ),
  );

  Widget _circle(String? id, Widget child, String label) {
    final on = id == selected;
    final fg = on ? Colors.white : Colors.black54;
    return GestureDetector(
      onTap: () => onSelect(id),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Column(
          children: [
            CircleAvatar(
              radius: 30,
              backgroundColor: on ? accent : const Color(0xFFE4E5EA),
              child: IconTheme(
                data: IconThemeData(color: fg, size: 28),
                child: DefaultTextStyle.merge(
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17, color: fg),
                  child: child,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(t(label), style: TextStyle(color: on ? Colors.black : Colors.black54)),
          ],
        ),
      ),
    );
  }
}

class SuspendedLabel extends StatelessWidget {
  const SuspendedLabel({super.key});

  @override
  Widget build(BuildContext context) => Row(
    children: [
      const Icon(Icons.circle, size: 12, color: accent),
      const SizedBox(width: 8),
      Text(t('Service suspended'), style: const TextStyle(color: Colors.black54)),
    ],
  );
}

/// On web the map is an HTML element that gets the browser's events even under
/// Flutter content. An invisible element between both keeps them from it.
Widget _eventBlocker() => HtmlElementView.fromTagName(tagName: 'div', isVisible: false);

/// Wraps a control drawn over a map, so that its taps and scrolls don't reach the map.
class MapOverlay extends StatelessWidget {
  final Widget child;
  const MapOverlay({super.key, required this.child});

  @override
  Widget build(BuildContext context) => kIsWeb
      ? Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(child: _eventBlocker()),
            child,
          ],
        )
      : child;
}

/// Goes right above a map and covers it while a sheet, dialog or menu is open.
class MapModalBlocker extends StatelessWidget {
  const MapModalBlocker({super.key});

  @override
  Widget build(BuildContext context) =>
      kIsWeb && ModalRoute.isCurrentOf(context) == false ? _eventBlocker() : const SizedBox.shrink();
}

class SettingsButton extends StatelessWidget {
  const SettingsButton({super.key});

  @override
  Widget build(BuildContext context) => IconButton(
    icon: const Icon(Icons.settings_outlined),
    tooltip: t('Settings'),
    onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen())),
  );
}

bool isIOS(BuildContext context) =>
    const [TargetPlatform.iOS, TargetPlatform.macOS].contains(Theme.of(context).platform);

typedef MenuOption = ({String label, bool destructive, VoidCallback onTap});

/// "More" button: action sheet on iOS, popup menu elsewhere.
class MoreButton extends StatelessWidget {
  final List<MenuOption> options;
  const MoreButton(this.options, {super.key});

  @override
  Widget build(BuildContext context) {
    if (!isIOS(context)) {
      return PopupMenuButton<int>(
        icon: const Icon(Icons.more_vert),
        itemBuilder: (_) => [
          for (final (i, o) in options.indexed)
            PopupMenuItem(
              value: i,
              child: Text(o.label, style: o.destructive ? const TextStyle(color: accent) : null),
            ),
        ],
        onSelected: (i) => options[i].onTap(),
      );
    }
    return IconButton(
      icon: const Icon(Icons.more_horiz),
      onPressed: () => showCupertinoModalPopup<void>(
        context: context,
        builder: (sheet) => CupertinoActionSheet(
          actions: [
            for (final o in options)
              CupertinoActionSheetAction(
                isDestructiveAction: o.destructive,
                onPressed: () {
                  Navigator.pop(sheet);
                  o.onTap();
                },
                child: Text(o.label),
              ),
          ],
          cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(sheet), child: Text(t('Cancel'))),
        ),
      ),
    );
  }
}

/// Dialog button in the platform style.
Widget dialogAction(BuildContext context, String label, VoidCallback onPressed, {bool primary = false}) =>
    isIOS(context)
    ? CupertinoDialogAction(isDefaultAction: primary, onPressed: onPressed, child: Text(label))
    : primary
    ? FilledButton(onPressed: onPressed, child: Text(label))
    : TextButton(onPressed: onPressed, child: Text(label));

/// Text field in the platform style.
Widget adaptiveField(
  BuildContext context,
  TextEditingController controller,
  String label, {
  bool autofocus = false,
  TextInputType? keyboardType,
}) => isIOS(context)
    ? Padding(
        padding: const EdgeInsets.only(top: 8),
        child: CupertinoTextField(
          controller: controller,
          placeholder: label,
          autofocus: autofocus,
          keyboardType: keyboardType,
        ),
      )
    : TextField(
        controller: controller,
        autofocus: autofocus,
        keyboardType: keyboardType,
        decoration: InputDecoration(labelText: label),
      );
