import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'i18n.dart';
import 'favorites.dart';
import 'line_screen.dart';
import 'line_type.dart';
import 'sources/source.dart';
import 'widgets.dart';

class LinesScreen extends StatefulWidget {
  const LinesScreen({super.key});

  @override
  State<LinesScreen> createState() => _LinesScreenState();
}

class _LinesScreenState extends State<LinesScreen> {
  String? _province; // null = favorites
  DataSource? _source; // null = all
  String? _operator; // company name; several operator ids can share one
  String _query = '';

  /// Groups opened or closed by hand; the others are as their type says.
  final _open = <LineGroup, bool>{};
  bool _isOpen(LineGroup group) => _open[group] ?? !group.type.collapsed;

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
        fillColor: Colors.white,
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
        if (source == null || Sources.owner(l.id) == source) l,
    ];
    final names = {for (final l in ofSource) ?opName(l)}.toList()..sort();
    final lines = ofSource
        .where((l) => _operator == null || opName(l) == _operator)
        .where((l) => _query.isEmpty || '${l.code} ${l.name}'.toLowerCase().contains(_query))
        .toList();
    final groups = groupLines(lines);
    // Nothing to skip, or already looking for something.
    final allOpen = _province == null || _query.isNotEmpty || groups.length == 1;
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
            menuStyle: const MenuStyle(backgroundColor: WidgetStatePropertyAll(Colors.white)),
            inputDecorationTheme: InputDecorationTheme(
              filled: true,
              fillColor: Colors.white,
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
      if (_province == null) SliverToBoxAdapter(child: SectionHeader(t('My favorite lines'))),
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
      for (final (group, lines) in groups) ...[
        SliverToBoxAdapter(
          child: _GroupHeader(
            group.title,
            lines.length,
            open: allOpen || _isOpen(group),
            onTap: allOpen ? null : () => setState(() => _open[group] = !_isOpen(group)),
          ),
        ),
        if (allOpen || _isOpen(group))
          SliverList.separated(
            itemCount: lines.length,
            separatorBuilder: (_, _) => const Divider(height: 1, indent: 16, endIndent: 16),
            itemBuilder: (_, i) => _tile(lines[i], group.network == null ? opName(lines[i]) : null),
          ),
      ],
      const SliverToBoxAdapter(child: SizedBox(height: 120)),
    ];
  }

  Widget _tile(Line line, String? operator) => Material(
    color: Colors.white,
    child: ListTile(
      contentPadding: const EdgeInsets.fromLTRB(16, 6, 4, 6),
      leading: LineBadge(line.code, line.color, textColor: line.textColor, size: 52),
      title: Text(line.name, style: const TextStyle(fontSize: 17)),
      subtitle: line.suspended
          ? const SuspendedLabel()
          : operator == null
          ? null
          : Text(operator, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: FavoriteLineStar(line),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => LineScreen(line))),
    ),
  );
}

/// Name of a group of lines and how many it has. Tapping it shows or hides them.
class _GroupHeader extends StatelessWidget {
  final String title;
  final int count;
  final bool open;

  /// Null if the group cannot be closed.
  final VoidCallback? onTap;
  const _GroupHeader(this.title, this.count, {required this.open, this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    expanded: onTap == null ? null : open,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 16, 12),
        child: Row(
          spacing: 8,
          children: [
            Expanded(
              child: Text(
                title.toUpperCase(),
                style: const TextStyle(fontWeight: FontWeight.w600, letterSpacing: 0.5, color: Colors.black87),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: const Color(0xFFE4E5EA), borderRadius: BorderRadius.circular(10)),
              child: Text('$count', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            ),
            if (onTap != null) Icon(open ? Icons.expand_more : Icons.chevron_right, color: Colors.black54),
          ],
        ),
      ),
    ),
  );
}
