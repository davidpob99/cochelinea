import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// UIKit tab bar (Liquid Glass on iOS 26+). Items are (label, SF Symbol).
class NativeTabBar extends StatefulWidget {
  final List<(String, String)> items;
  final int selected;
  final ValueChanged<int> onTap;
  const NativeTabBar({super.key, required this.items, required this.selected, required this.onTap});

  @override
  State<NativeTabBar> createState() => _NativeTabBarState();
}

class _NativeTabBarState extends State<NativeTabBar> {
  MethodChannel? _channel;
  bool? _dark;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final dark = Theme.brightnessOf(context) == Brightness.dark;
    if (dark == _dark) return;
    _dark = dark;
    _channel?.invokeMethod('dark', dark);
  }

  @override
  void didUpdateWidget(NativeTabBar old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) _channel?.invokeMethod('select', widget.selected);
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 50 + MediaQuery.paddingOf(context).bottom,
    child: UiKitView(
      key: ValueKey(widget.items.map((i) => i.$1).join()),
      viewType: 'native-tab-bar',
      creationParams: {
        'items': [
          for (final (label, symbol) in widget.items) [label, symbol],
        ],
        'selected': widget.selected,
        'dark': _dark,
      },
      creationParamsCodec: const StandardMessageCodec(),
      onPlatformViewCreated: (id) => _channel = MethodChannel('native-tab-bar/$id')
        ..setMethodCallHandler((call) async => widget.onTap(call.arguments as int))
        ..invokeMethod('dark', _dark), // it may have changed while the view was being created
    ),
  );
}
