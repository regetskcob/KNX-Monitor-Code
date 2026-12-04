import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:horizont/horizont.dart';

import '../catalog_store.dart';
import '../knx/demo_tunnel.dart';
import '../knx/group_catalog.dart';
import '../l10n/locale_controller.dart';
import '../model/learning.dart';
import '../theme/app_icons.dart';
import '../theme/palette.dart';
import '../theme/tokens.dart';
import 'common.dart';
import 'figure_box.dart';

/// Opens lessons and the quiz, also without a connection. With [onTry] (in the monitor) each
/// lesson's "try it" is a link: it closes the lessons and goes to that place.
Future<void> openLearn(BuildContext context, {void Function(LessonTarget target)? onTry}) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => LearnScreen(onTry: onTry)));

/// Explains [term] in one sentence with an example from the loaded project
/// (otherwise from the demo house).
Future<void> showTerm(BuildContext context, Term term, {bool more = true}) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  builder: (sheet) {
    final theme = Theme.of(sheet);
    final hz = sheet.hz;
    final own = CatalogStore.instance.catalog;
    final example = term.example(own) ?? term.example(demoCatalog());
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Gap.gutter, 0, Gap.gutter, Gap.gutter),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(term.title, style: theme.textTheme.titleMedium),
            const SizedBox(height: Gap.item),
            Text(term.explanation, style: theme.textTheme.bodyMedium),
            if (example != null) ...[
              const SizedBox(height: Gap.item),
              Text(example, style: theme.textTheme.bodyMedium?.copyWith(color: hz.textMuted)),
            ],
            if (more) ...[
              const SizedBox(height: Gap.inner),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: () {
                    Navigator.pop(sheet);
                    openLearn(context);
                  },
                  icon: const Icon(AppIcons.learn, size: HzIconSize.row),
                  label: Text(s.glossaryMore),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  },
);

/// Tappable technical terms as chips.
class TermChips extends StatelessWidget {
  const TermChips({super.key, required this.terms, this.more = true});

  final List<Term> terms;

  /// Whether the sheet points to the lessons and the quiz.
  final bool more;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: HzSpace.s8,
    runSpacing: HzSpace.s4,
    children: [
      for (final t in terms)
        ActionChip(
          avatar: const Icon(AppIcons.glossary, size: HzIconSize.inline),
          label: Text(t.title),
          onPressed: () => showTerm(context, t, more: more),
        ),
    ],
  );
}

/// Learning on your own installation: terms, five lessons, a mini quiz.
class LearnScreen extends StatelessWidget {
  const LearnScreen({super.key, this.onTry});

  /// Leads to the place a lesson talks about; `null` outside the monitor (plain text then).
  final void Function(LessonTarget target)? onTry;

  void _open(BuildContext context, String title, List<Widget> children) => unawaited(
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(title)),
          body: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: Widths.reading),
              child: ListView(padding: Gap.page, children: children),
            ),
          ),
        ),
      ),
    ),
  );

  /// What a lesson says: text, what to try, its terms. [depth] is the number of pages to close
  /// before the monitor shows the place: the lesson's own page and the lessons, or the lessons only.
  List<Widget> _lesson(BuildContext context, Lesson lesson, {required int depth, TextStyle? style}) {
    final theme = Theme.of(context);
    return [
      Text(lesson.text, style: style ?? theme.textTheme.bodyLarge),
      const SizedBox(height: Gap.section),
      if (onTry case final go?)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () {
              final navigator = Navigator.of(context);
              for (var i = 0; i < depth; i++) {
                navigator.pop();
              }
              go(lesson.target);
            },
            icon: const Icon(AppIcons.next, size: HzIconSize.row),
            label: Text(s.lessonsTry(lesson.tryIt), textAlign: TextAlign.start),
          ),
        )
      else
        Text(s.lessonsTry(lesson.tryIt), style: theme.textTheme.bodyMedium?.copyWith(color: context.hz.textMuted)),
      const SizedBox(height: Gap.section),
      TermChips(terms: lesson.terms, more: false),
    ];
  }

  /// Phone and narrow windows: lists that open a page per lesson.
  List<Widget> _lists(BuildContext context) => [
    SectionHead(s.lessonsLessons, count: lessons.length),
    RowCard(
      children: [
        for (final lesson in lessons)
          CardRow(
            title: lesson.title,
            meta: s.lessonsKind,
            onTap: () => _open(context, lesson.title, _lesson(context, lesson, depth: 2)),
          ),
      ],
    ),
    SectionHead(s.lessonsPractice),
    RowCard(
      children: [
        CardRow(title: s.quizTitle, meta: s.quizMeta, onTap: () => _open(context, s.quizTitle, const [_Quiz()])),
        CardRow(
          title: s.glossaryTitle,
          meta: s.lessonsTermCount(Term.values.length),
          onTap: () => _open(context, s.glossaryTitle, [TermChips(terms: Term.values, more: false)]),
        ),
      ],
    ),
  ];

  /// A lesson as a card that says everything itself: nothing to open.
  Widget _lessonCard(BuildContext context, Lesson lesson) => SectionCard(
    title: lesson.title,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: _lesson(context, lesson, depth: 1, style: Theme.of(context).textTheme.bodyMedium),
    ),
  );

  List<Widget> _practiceCards() => [
    const _Quiz(),
    SectionCard(
      title: s.glossaryTitle,
      count: Term.values.length,
      child: TermChips(terms: Term.values, more: false),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final figures = FigureBox(
      figures: [
        (label: s.lessonsLessons, value: formatInt(lessons.length), status: null),
        (label: s.glossaryTitle, value: formatInt(Term.values.length), status: null),
      ],
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(s.lessonsTitle),
        actions: [InfoAction(title: s.lessonsTitle, text: s.lessonsIntro)],
      ),
      // By width: lists in a reading column; from two card columns on, the lessons as cards with
      // quiz and terms below; from three on, quiz and terms as their own column on the right.
      body: LayoutBuilder(
        builder: (context, box) {
          final columns = RowColumns.columnsFor(
            context,
            box.maxWidth.clamp(0, Widths.wide) - 2 * Gap.gutter,
            _cardWidth,
            gap: Gap.section,
          );
          if (columns == 1) {
            return Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: Widths.reading),
                child: ListView(padding: Gap.page, children: [figures, ..._lists(context)]),
              ),
            );
          }
          final lessonCards = CardColumns(
            minWidth: 0,
            maxColumns: 2,
            children: [for (final lesson in lessons) _lessonCard(context, lesson)],
          );
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: Widths.wide),
              child: ListView(
                padding: Gap.page,
                children: [
                  figures,
                  if (columns == 2) ...[
                    SectionHead(s.lessonsLessons, count: lessons.length),
                    lessonCards,
                    SectionHead(s.lessonsPractice),
                    CardColumns(minWidth: 0, maxColumns: 2, children: _practiceCards()),
                  ] else
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: Gap.section,
                      children: [
                        Expanded(
                          flex: 2,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SectionHead(s.lessonsLessons, count: lessons.length),
                              lessonCards,
                            ],
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SectionHead(s.lessonsPractice),
                              ..._practiceCards().expand((c) => [c, const SizedBox(height: Gap.section)]),
                            ],
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// Narrowest card a lesson still reads well in.
  static const _cardWidth = 320.0;
}

/// Mini quiz: questions from your own project, or from the demo house without one.
class _Quiz extends StatefulWidget {
  const _Quiz();

  @override
  State<_Quiz> createState() => _QuizState();
}

class _QuizState extends State<_Quiz> {
  List<QuizQuestion>? _quiz;
  bool _demo = false;
  int _index = 0;
  final _answers = <int, int>{};

  void _start() {
    final own = CatalogStore.instance.catalog;
    final GroupCatalog source = own.isEmpty ? demoCatalog() : own;
    setState(() {
      _demo = own.isEmpty;
      _quiz = buildQuiz(source);
      _index = 0;
      _answers.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hz = context.hz;
    final quiz = _quiz;
    if (quiz == null) {
      return SectionCard(
        title: s.quizTitle,
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton(onPressed: _start, child: Text(s.quizStart)),
        ),
      );
    }
    if (_index >= quiz.length) {
      return SectionCard(
        title: s.quizTitle,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(s.quizResult(quizScore(quiz, _answers), quiz.length), style: theme.textTheme.titleMedium),
            const SizedBox(height: Gap.inner),
            OutlinedButton(onPressed: _start, child: Text(s.quizAgain)),
          ],
        ),
      );
    }
    final q = quiz[_index];
    final answered = _answers[_index];
    return SectionCard(
      title: s.quizTitle,
      trailing: Kennung(s.quizProgress(_index + 1, quiz.length)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_demo) ...[
            Text(s.quizDemoNote, style: theme.textTheme.bodySmall?.copyWith(color: hz.textMuted)),
            const SizedBox(height: Gap.item),
          ],
          Text(q.question, style: theme.textTheme.titleSmall),
          const SizedBox(height: Gap.item),
          for (final (i, a) in q.answers.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: HzSpace.s8),
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(alignment: AlignmentDirectional.centerStart),
                onPressed: answered != null ? null : () => setState(() => _answers[_index] = i),
                // Right/wrong with a symbol and a word, not just color.
                icon: answered == null
                    ? const Icon(AppIcons.unselected, size: HzIconSize.row)
                    : Icon(
                        i == q.correct
                            ? AppIcons.success
                            : (i == answered ? HorizontStatus.critical.icon : AppIcons.unselected),
                        size: HzIconSize.row,
                        color: i == q.correct ? hz.positive : (i == answered ? hz.critical : null),
                      ),
                label: Text(a),
              ),
            ),
          if (answered != null) ...[
            const SizedBox(height: HzSpace.s4),
            Text(
              answered == q.correct ? s.quizRight : s.quizWrong,
              style: theme.textTheme.titleSmall?.copyWith(color: answered == q.correct ? hz.positive : hz.critical),
            ),
            const SizedBox(height: HzSpace.s4),
            Text(q.term.explanation, style: theme.textTheme.bodyMedium),
            const SizedBox(height: Gap.inner),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FilledButton(onPressed: () => setState(() => _index++), child: Text(s.quizNext)),
            ),
          ],
        ],
      ),
    );
  }
}
