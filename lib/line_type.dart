import 'i18n.dart';
import 'models.dart';
import 'sources/source.dart';

/// Kinds of line, in the order the lines screen shows them within their network.
enum LineType {
  // City networks.
  urban('Urban', 'Urban lines'),
  shuttle('Shuttles and university'),
  university('University'),
  morning('Early morning', null, true),
  industrial('Industrial estates', null, true),
  owl('Night owl', null, true),
  night('Night', 'Night lines', true),
  football('Football', null, true),
  // Buscyl.
  metropolitan('Metropolitan', 'Metropolitan lines'),
  regular('Regular without booking', 'Regular lines without booking'),
  booked('Regular with booking', 'Regular lines with booking'),
  onDemand('On demand', null, true),
  joint('Shared with school transport', null, true),
  other('Other', 'Other lines'),
  // Trains.
  cercanias('Cercanías'),
  proximidad('Proximidad'),
  regional('Regional'),
  avant('Avant'),
  otherTrain('Other', 'Other lines');

  /// Keys of its text for one line and for a group of them.
  final String _one, _group;

  /// Whether its group starts closed: long, or of little use to most people.
  final bool collapsed;
  const LineType(this._one, [String? group, this.collapsed = false]) : _group = group ?? _one;
}

/// A type of line within its network; Buscyl's lines have none.
typedef LineGroup = ({LineType type, String? network});

String _label(LineGroup g, String text) => g.network == null ? t(text) : '${g.network} · ${t(text)}';

extension LineGroupLabels on LineGroup {
  /// For the header of the group.
  String get title => _label(this, type._group);

  /// For one of its lines.
  String get label => _label(this, type._one);
}

LineGroup lineGroup(Line line) {
  final source = Sources.owner(line.id);
  return switch (source.id) {
    'buscyl' => (type: _buscyl[line.json['type']] ?? LineType.other, network: null),
    'renfe' => (type: _renfe[line.operatorId] ?? LineType.otherTrain, network: t('Trains')),
    final id => (type: _urban(id, line.code), network: source.name),
  };
}

/// Buscyl's own types (sLineType).
const _buscyl = {
  'Metropolitana': LineType.metropolitan,
  'Regular sin reserva': LineType.regular,
  'Regular con reserva': LineType.booked,
  'Demanda': LineType.onDemand,
  'Prestación conjunta': LineType.joint,
};

/// tool/build_renfe.dart makes each product an operator.
const _renfe = {
  'renfe:C': LineType.cercanias,
  'renfe:PR': LineType.proximidad,
  'renfe:R': LineType.regional,
  'renfe:AV': LineType.avant,
};

/// The feeds of the city networks do not tell the type: only the code does.
LineType _urban(String source, String code) => switch ((source, code)) {
  ('auvasa', 'LP' || 'LC' || 'LD') => LineType.shuttle,
  ('auvasa', _) => switch (RegExp(r'^([A-Z]+)\d+$').firstMatch(code)?[1]) {
    'U' => LineType.shuttle,
    'M' => LineType.morning,
    'P' || 'PSC' => LineType.industrial,
    'B' => LineType.owl,
    'F' => LineType.football,
    _ => LineType.urban,
  },
  ('burgos', '73') => LineType.industrial,
  ('burgos', '87' || '88') => LineType.owl,
  ('salamanca', '91' || '92') => LineType.night,
  ('segovia', 'B') => LineType.owl,
  ('leon', '534') => LineType.university,
  _ => LineType.urban,
};

/// [lines] by group: city networks, Buscyl and trains. Each group keeps the order of its lines.
List<(LineGroup, List<Line>)> groupLines(Iterable<Line> lines) {
  final groups = <LineGroup, List<Line>>{};
  final network = <LineGroup, int>{};
  for (final l in lines) {
    final group = lineGroup(l);
    groups.putIfAbsent(group, () => []).add(l);
    final source = Sources.owner(l.id);
    network[group] ??= switch (source.id) {
      'buscyl' => Sources.all.length,
      'renfe' => Sources.all.length + 1,
      _ => Sources.all.indexOf(source),
    };
  }
  final sorted = groups.keys.toList()
    ..sort((a, b) {
      final byNetwork = network[a]!.compareTo(network[b]!);
      return byNetwork != 0 ? byNetwork : a.type.index.compareTo(b.type.index);
    });
  return [for (final g in sorted) (g, groups[g]!)];
}
