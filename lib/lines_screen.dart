import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'i18n.dart';
import 'favorites.dart';
import 'line_screen.dart';
import 'sources/source.dart';
import 'theme.dart';
import 'widgets.dart';

class LinesScreen extends StatefulWidget {
  const LinesScreen({super.key});

  @override
  State<LinesScreen> createState() => _LinesScreenState();
}

class _LinesScreenState extends State<LinesScreen> {
  String? _province; // null = favorites
  TransitSource? _source; // null = all
  String? _operator; // company name; several operator ids can share one
  String _query = '';
  final _operators = Api.operators().then((ops) => {for (final o in ops) o.id: o.name});
  late var _data = _load(null);

  Future<(List<Line>, Map<String, String>)> _load(String? province) =>
      (province == null ? Future.value(<Line>[]) : Api.lines(provinceId: province), _operators).wait;

  void _select(String? id) => setState(() {
    _province = id;
    _source = null;
    _operator = null;
    _data = _load(id);
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: const AppHeader(),
    body: ListenableBuilder(
      listenable: Favorites.instance,
      builder: (context, _) => FutureBuilder(
        future: _data,
        builder: (context, snap) => CustomScrollView(
          slivers: [
            SliverToBoxAdapter(child: _searchField()),
            SliverToBoxAdapter(child: ProvinceCircles(_province, _select)),
            if (snap.hasData)
              ..._results(_province == null ? Favorites.instance.lines : snap.data!.$1, snap.data!.$2)
            else
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Center(
                    child: snap.hasError ? Text(t('Could not load lines')) : const CircularProgressIndicator(),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );

  Widget _searchField() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
    child: TextField(
      onChanged: (v) => setState(() => _query = v.toLowerCase()),
      decoration: InputDecoration(
        hintText: t('Search line'),
        prefixIcon: const Icon(Icons.search),
        filled: true,
        fillColor: context.colors.surface,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(32), borderSide: BorderSide.none),
      ),
    ),
  );

  List<Widget> _results(List<Line> all, Map<String, String> operatorNames) {
    String? opName(Line l) => operatorNames[l.operatorId] ?? l.operatorId;
    final sources = sourcesOf(all.map((l) => l.id));
    // The chosen source may be gone, e.g. after removing its last favorite.
    final source = sources.contains(_source) ? _source : null;
    final ofSource = [
      for (final l in all)
        if (source == null || Sources.of(l.id) == source) l,
    ];
    final names = {for (final l in ofSource) ?opName(l)}.toList()..sort();
    final lines = ofSource
        .where((l) => _operator == null || opName(l) == _operator)
        .where((l) => _query.isEmpty || '${l.code} ${l.name}'.toLowerCase().contains(_query))
        .toList();
    return [
      SliverToBoxAdapter(
        child: SourceFilter(
          sources,
          source,
          (s) => setState(() {
            _source = s;
            _operator = null;
          }),
        ),
      ),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: DropdownMenu<String?>(
            key: ValueKey('$_province-${source?.id}-${lang.value}'),
            initialSelection: _operator,
            expandedInsets: EdgeInsets.zero,
            enableFilter: true,
            requestFocusOnTap: true,
            hintText: t('All operators'),
            leadingIcon: const Icon(Icons.business_outlined),
            menuHeight: 400,
            menuStyle: MenuStyle(backgroundColor: WidgetStatePropertyAll(context.colors.surface)),
            inputDecorationTheme: InputDecorationTheme(
              filled: true,
              fillColor: context.colors.surface,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(32), borderSide: BorderSide.none),
            ),
            onSelected: (id) => setState(() => _operator = id),
            dropdownMenuEntries: [
              DropdownMenuEntry(value: null, label: t('All operators')),
              for (final n in names) DropdownMenuEntry(value: n, label: n),
            ],
          ),
        ),
      ),
      SliverToBoxAdapter(child: SectionHeader(_province == null ? t('My favorite lines') : t('Lines'))),
      if (lines.isEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              _province == null && all.isEmpty ? t('Tap the star on a line to add it here.') : t('No lines found.'),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      SliverPadding(
        padding: const EdgeInsets.only(bottom: 120),
        sliver: SliverList.separated(
          itemCount: lines.length,
          separatorBuilder: (_, _) => const Divider(height: 1, indent: 16, endIndent: 16),
          itemBuilder: (_, i) => Material(
            color: context.colors.surface,
            child: ListTile(
              contentPadding: const EdgeInsets.fromLTRB(16, 6, 4, 6),
              leading: LineBadge(lines[i].code, lines[i].color, textColor: lines[i].textColor, size: 52),
              title: Text(lines[i].name, style: const TextStyle(fontSize: 17)),
              subtitle: lines[i].suspended
                  ? const SuspendedLabel()
                  : Text(opName(lines[i]) ?? '', maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: FavoriteLineStar(lines[i]),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => LineScreen(lines[i]))),
            ),
          ),
        ),
      ),
    ];
  }
}
