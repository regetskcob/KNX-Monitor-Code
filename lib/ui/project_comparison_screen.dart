import 'package:material_ui/material_ui.dart';
import 'package:horizont/horizont.dart';

import '../catalog_store.dart';
import '../export/pdf_export.dart';
import '../knx/telegram.dart';
import '../l10n/locale_controller.dart';
import '../model/customer.dart';
import '../model/installation.dart';
import '../model/project_comparison.dart';
import '../model/project_states.dart';
import '../theme/app_icons.dart';
import '../theme/palette.dart';
import '../theme/tokens.dart';
import 'catalog_actions.dart' show importCatalog;
import 'common.dart';
import 'figure_box.dart';
import 'telegram_row.dart' show formatDate, formatTime;

/// Which entries the list shows.
enum _Target { all, groups, devices }

/// Name of a project state for pickers and the PDF: since when, and which project or file. When
/// another state of [all] starts on the same day, the time tells them apart.
String projectStateLabel(ProjectState state, {Iterable<ProjectState> all = const []}) {
  final from = state.from;
  final sameDay =
      from != null && all.any((o) => !identical(o, state) && o.from != null && DateUtils.isSameDay(o.from, from));
  final since = from == null
      ? null
      : (sameDay ? '${formatDate(from)} ${formatTime(from, seconds: false)}' : formatDate(from));
  final date = since == null ? s.projectStateFromStart : s.projectStateSince(since);
  final names = {
    for (final n in [state.project, state.name])
      if (n != null && n.trim().isNotEmpty) n.trim(),
  };
  return [date, ...names].join(metaSeparator);
}

/// Project comparison (Pro): two project states side by side, what was added, removed and changed
/// in group addresses and devices, filterable, and as a PDF for the customer.
class ProjectComparisonScreen extends StatefulWidget {
  const ProjectComparisonScreen({super.key, this.older, this.newer});

  /// States to start with; by default the one before the current and the current one.
  final int? older;
  final int? newer;

  @override
  State<ProjectComparisonScreen> createState() => _ProjectComparisonScreenState();
}

class _ProjectComparisonScreenState extends State<ProjectComparisonScreen> {
  final _store = CatalogStore.instance;
  final _search = TextEditingController();

  late int? _older = widget.older;
  late int? _newer = widget.newer;
  ProjectDiffKind? _kind;
  _Target _target = _Target.all;
  String _query = '';

  /// Last comparison and the pair it is for: rebuilding two states is the expensive part.
  ProjectComparison? _cached;
  (int, int)? _cachedFor;

  @override
  void initState() {
    super.initState();
    _store.addListener(_changed);
  }

  @override
  void dispose() {
    _store.removeListener(_changed);
    _search.dispose();
    super.dispose();
  }

  /// States were imported, removed or redated: start again from the default pair.
  void _changed() => setState(() {
    _older = null;
    _newer = null;
    _cached = null;
    _cachedFor = null;
  });

  ProjectComparison _compare(int older, int newer) {
    if (_cachedFor != (older, newer) || _cached == null) {
      _cached = _store.compareProjectStates(older, newer);
      _cachedFor = (older, newer);
    }
    return _cached!;
  }

  void _resetFilter() {
    _search.clear();
    setState(() {
      _kind = null;
      _target = _Target.all;
      _query = '';
    });
  }

  bool _matches(ProjectDiff<Object?> d, String address) {
    if (_kind != null && d.kind != _kind) return false;
    final q = _query.trim().toLowerCase();
    return q.isEmpty || d.name.toLowerCase().contains(q) || address.contains(q);
  }

  Future<void> _pdf(BuildContext button, ProjectComparison c, List<ProjectState> states) async {
    final id = InstallationStore.instance.active.id;
    final record = CustomerStore.instance.record(id);
    await sharePdf(
      button,
      () async => ProjectComparisonPdf(
        c,
        before: projectStateLabel(states[c.older], all: states),
        after: projectStateLabel(states[c.newer], all: states),
        customer: record.customer,
        site: record.site,
        project: InstallationStore.instance.active.name,
      ),
      pdfName(s.pcTitle),
      origin: rectOf(button),
    );
  }

  @override
  Widget build(BuildContext context) {
    final states = _store.projectStates;
    final pair = defaultComparison(states.length);
    return Scaffold(
      appBar: AppBar(
        title: BarTitle(s.pcTitle),
        actions: [InfoAction(title: s.pcTitle, text: s.pcExplain)],
      ),
      body: pair == null
          // The way out as the first step: importing the changed project makes the second state.
          ? HorizontEmptyHint(
              icon: AppIcons.compare,
              text: s.pcNeedTwo,
              detail: s.pcNeedTwoDetail,
              action: (label: s.pcImport, onPressed: () => importCatalog(context)),
            )
          : LayoutBuilder(
              builder: (context, box) => _body(
                context,
                states,
                older: (_older ?? pair.older).clamp(0, states.length - 1),
                newer: (_newer ?? pair.newer).clamp(0, states.length - 1),
                width: box.maxWidth,
              ),
            ),
    );
  }

  Widget _body(
    BuildContext context,
    List<ProjectState> states, {
    required int older,
    required int newer,
    required double width,
  }) {
    final gutter = Gap.gutterFor(width);
    final wide = width >= Breakpoints.medium;
    final c = _compare(older, newer);
    // The pickers keep what was chosen (before may be the later state); the comparison is ordered.
    final header = <Widget>[_pickers(states, older: older, newer: newer, wide: wide)];
    final rows = <Widget Function()>[];
    if (c.sameState) {
      header.add(
        Padding(
          padding: const EdgeInsets.only(top: Gap.section),
          child: HorizontEmptyHint(icon: AppIcons.compare, text: s.pcSameState, detail: s.pcSameStateDetail),
        ),
      );
    } else {
      header
        ..add(const SizedBox(height: Gap.section))
        ..add(_figures(c, states));
      if (c.isEmpty) {
        header.add(
          Padding(
            padding: const EdgeInsets.only(top: Gap.section),
            child: HorizontEmptyHint(icon: AppIcons.compare, text: s.pcNoDifferences),
          ),
        );
      } else {
        header
          ..add(const SizedBox(height: Gap.section))
          ..add(_filters(wide: wide));
        rows.addAll(_rows(c));
        if (rows.isEmpty) {
          header.add(
            Padding(
              padding: const EdgeInsets.only(top: Gap.section),
              child: HorizontEmptyHint(
                icon: AppIcons.search,
                text: s.pcNoMatch,
                action: (label: s.pcShowAll, onPressed: _resetFilter),
              ),
            ),
          );
        }
      }
    }
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: Widths.dashboard),
        // Built row by row: a renumbered project has thousands of differences.
        child: ListView.builder(
          padding: EdgeInsets.fromLTRB(gutter, Gap.page.top, gutter, Gap.page.bottom),
          itemCount: header.length + rows.length,
          itemBuilder: (context, i) => i < header.length ? header[i] : rows[i - header.length](),
        ),
      ),
    );
  }

  Widget _pickers(List<ProjectState> states, {required int older, required int newer, required bool wide}) {
    Widget picker(String label, int value, ValueChanged<int> onChanged) => HorizontField(
      label: label,
      child: DropdownButtonFormField<int>(
        // Keyed by value: swapping replaces the selection, which `initialValue` alone would keep.
        key: ValueKey('$label$value'),
        initialValue: value,
        isExpanded: true,
        // One line in the field, the full name in the menu.
        selectedItemBuilder: (context) => [
          for (var i = states.length - 1; i >= 0; i--)
            Text(projectStateLabel(states[i], all: states), maxLines: 1, overflow: TextOverflow.ellipsis),
        ],
        items: [
          // Newest first, as on the list of states.
          for (var i = states.length - 1; i >= 0; i--)
            DropdownMenuItem(
              value: i,
              child: Text(
                i == states.length - 1
                    ? '${projectStateLabel(states[i], all: states)}$metaSeparator${s.projectStateCurrent}'
                    : projectStateLabel(states[i], all: states),
              ),
            ),
        ],
        onChanged: (v) {
          if (v != null) onChanged(v);
        },
      ),
    );
    final before = picker(s.pcBefore, older, (v) => setState(() => _older = v));
    final after = picker(s.pcAfter, newer, (v) => setState(() => _newer = v));
    final swap = IconButton(
      tooltip: s.pcSwap,
      icon: const Icon(AppIcons.swap),
      onPressed: () => setState(() {
        _older = newer;
        _newer = older;
      }),
    );
    if (wide) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(child: before),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: HzSpace.s4),
            child: swap,
          ),
          Expanded(child: after),
        ],
      );
    }
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              before,
              const SizedBox(height: Gap.item),
              after,
            ],
          ),
        ),
        const SizedBox(width: HzSpace.s4),
        swap,
      ],
    );
  }

  Widget _figures(ProjectComparison c, List<ProjectState> states) {
    int count(ProjectDiffKind k) => c.groupCount(k) + c.deviceCount(k);
    return FigureBox(
      figures: [
        (label: s.pcTotal, value: formatInt(c.total), status: null),
        for (final k in ProjectDiffKind.values)
          (label: projectDiffKindLabel(k), value: formatInt(count(k)), status: null),
      ],
      // Also without differences: "nothing changed" is a result the customer may want in writing.
      action: Builder(
        builder: (button) => FilledButton.icon(
          onPressed: () => _pdf(button, c, states),
          icon: const Icon(AppIcons.pdf, size: HzIconSize.row),
          label: Text(s.pcPdf),
        ),
      ),
    );
  }

  Widget _filters({required bool wide}) {
    final kind = FilterBar<ProjectDiffKind?>(
      segments: [
        ButtonSegment(value: null, label: Text(s.pcFilterAll)),
        for (final k in ProjectDiffKind.values) ButtonSegment(value: k, label: Text(projectDiffKindLabel(k))),
      ],
      selected: _kind,
      onChanged: (v) => setState(() => _kind = v),
    );
    final target = FilterBar<_Target>(
      segments: [
        ButtonSegment(value: _Target.all, label: Text(s.pcFilterAll)),
        ButtonSegment(value: _Target.groups, label: Text(s.pcFilterGroups), tooltip: s.pcGroups),
        ButtonSegment(value: _Target.devices, label: Text(s.pcDevices)),
      ],
      selected: _target,
      onChanged: (v) => setState(() => _target = v),
    );
    final search = TextField(
      controller: _search,
      autocorrect: false,
      onChanged: (q) => setState(() => _query = q),
      decoration: InputDecoration(prefixIcon: const Icon(AppIcons.search), hintText: s.pcSearch),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Gap.item,
      children: [
        if (wide)
          Row(
            spacing: Gap.item,
            children: [
              Expanded(child: kind),
              Expanded(child: target),
            ],
          )
        else ...[
          kind,
          target,
        ],
        search,
      ],
    );
  }

  /// Headings and rows of what the filters let through: group addresses first, then devices, each
  /// by new, removed and changed.
  List<Widget Function()> _rows(ProjectComparison c) {
    final out = <Widget Function()>[];
    void add<T>(
      String target,
      List<ProjectDiff<T>> diffs,
      String Function(int) address,
      String? Function(ProjectDiff<T>) detail,
    ) {
      for (final kind in ProjectDiffKind.values) {
        final rows = [
          for (final d in diffs)
            if (d.kind == kind && _matches(d, address(d.address))) d,
        ];
        if (rows.isEmpty) continue;
        final title = '$target$metaSeparator${projectDiffKindLabel(kind)}';
        out.add(
          () => Padding(
            padding: const EdgeInsets.only(top: Gap.section, bottom: HzSpace.s4),
            child: Semantics(header: true, child: SectionTitle(title, count: rows.length)),
          ),
        );
        for (final d in rows) {
          out.add(
            () => _DiffRow(
              address: address(d.address),
              name: d.name,
              lines: kind == ProjectDiffKind.changed
                  ? [for (final f in d.fields) projectFieldChangeText(f)]
                  : [?detail(d)],
            ),
          );
        }
      }
    }

    if (_target != _Target.devices) add(s.pcGroups, c.groups, formatGroup, groupDiffDetail);
    if (_target != _Target.groups) add(s.pcDevices, c.devices, formatIndividual, deviceDiffDetail);
    return out;
  }
}

/// One difference: address in monospace, name, and below it what changed (or group and type).
class _DiffRow extends StatelessWidget {
  const _DiffRow({required this.address, required this.name, required this.lines});

  final String address;
  final String name;
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hz = context.hz;
    final muted = theme.textTheme.bodySmall?.copyWith(color: hz.textMuted);
    return MergeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: hz.line, width: Lines.hairline),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: HzSpace.s8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '$address  ',
                      style: context.mono(theme.textTheme.bodySmall).copyWith(color: hz.textMuted),
                    ),
                    TextSpan(text: name),
                  ],
                ),
                style: theme.textTheme.bodyMedium,
              ),
              for (final line in lines) Text(line, style: muted),
            ],
          ),
        ),
      ),
    );
  }
}
