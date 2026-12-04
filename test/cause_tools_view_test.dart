import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:knx_monitor/catalog_store.dart';
import 'package:knx_monitor/knx/demo_tunnel.dart';
import 'package:knx_monitor/knx/group_catalog.dart';
import 'package:knx_monitor/knx/telegram.dart';
import 'package:knx_monitor/l10n/app_localizations.dart';
import 'package:knx_monitor/l10n/delegates.dart';
import 'package:knx_monitor/model/history_store.dart';
import 'package:knx_monitor/model/history_window.dart';
import 'package:knx_monitor/model/plan.dart';
import 'package:knx_monitor/model/telegram_log.dart';
import 'package:knx_monitor/theme/app_theme.dart';
import 'package:knx_monitor/ui/cause_chain_view.dart';
import 'package:knx_monitor/ui/cause_tools.dart';
import 'package:knx_monitor/ui/details_sheet.dart';
import 'package:knx_monitor/ui/monitor_screen.dart';
import 'package:knx_monitor/ui/more_menu.dart';
import 'package:knx_monitor/ui/scene_inspector_screen.dart';
import 'package:knx_monitor/ui/tool_shell.dart';
import 'package:knx_monitor/ui/who_switched_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'window.dart';

int _ga(String s) => parseGroup(s)!;
int _pa(String s) => parseIndividual(s)!;

final _t0 = DateTime(2026, 11, 20, 23, 10);

Telegram _t(int ms, String source, String ga, int value, {bool small = true, DateTime? at}) => Telegram(
  time: (at ?? _t0).add(Duration(milliseconds: ms)),
  source: _pa(source),
  destination: _ga(ga),
  type: TelegramType.write,
  data: Uint8List.fromList([value]),
  isSmall: small,
);

GroupLink _send(String pa) => GroupLink(device: _pa(pa), sends: true);
GroupLink _hear(String pa) => GroupLink(device: _pa(pa));

final _catalog = GroupCatalog(
  {
    for (final g in [
      GroupInfo(
        address: _ga('0/0/1'),
        name: 'Szene Wohnen',
        dpt: const Dpt(18, 1),
        links: [_send('1.1.200'), _hear('1.1.10'), _hear('1.1.11')],
      ),
      GroupInfo(address: _ga('1/4/0'), name: 'WZ Decke Rückmeldung', dpt: const Dpt(1, 1), links: [_send('1.1.10')]),
      GroupInfo(
        address: _ga('1/4/1'),
        name: 'WZ Stehlampe Rückmeldung',
        dpt: const Dpt(1, 1),
        links: [_send('1.1.11')],
      ),
      GroupInfo(
        address: _ga('8/0/0'),
        name: 'Flur Präsenz',
        dpt: const Dpt(1, 18),
        links: [_send('1.1.60'), _hear('1.1.150')],
      ),
      GroupInfo(
        address: _ga('1/1/9'),
        name: 'Flur Licht',
        dpt: const Dpt(1, 1),
        links: [_send('1.1.150'), _hear('1.1.19')],
      ),
    ])
      g.address: g,
  },
  devices: {
    _pa('1.1.200'): DeviceInfo(address: _pa('1.1.200'), name: 'Szenentaster Wohnen'),
    _pa('1.1.150'): DeviceInfo(address: _pa('1.1.150'), name: 'Logikmodul'),
  },
);

/// Two recalls of scene 2, a presence detector that makes the logic switch the
/// hall light twice at night, and a push button once in the morning.
List<Telegram> _traffic() => [
  _t(0, '1.1.200', '0/0/1', 1, small: false),
  _t(120, '1.1.10', '1/4/0', 1),
  _t(180, '1.1.11', '1/4/1', 1),
  _t(1000, '1.1.60', '8/0/0', 1),
  _t(1300, '1.1.150', '1/1/9', 1),
  _t(60000, '1.1.200', '0/0/1', 1, small: false),
  _t(60130, '1.1.10', '1/4/0', 1),
  _t(120000, '1.1.60', '8/0/0', 1),
  _t(120250, '1.1.150', '1/1/9', 1),
  _t(0, '1.1.70', '1/1/9', 0, at: DateTime(2026, 11, 21, 7)),
];

Widget _app(Widget home) => MaterialApp(
  theme: AppTheme.light(),
  locale: const Locale('de'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: appLocalizationsDelegates,
  home: home,
);

void main() {
  late TelegramLog log;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    CatalogStore.instance.catalog = _catalog;
    log = _LiveLog()..addAll(_traffic());
  });
  tearDown(() {
    log.dispose();
    CatalogStore.instance.catalog = GroupCatalog.empty;
    Plan.instance.value = Tier.pro;
  });

  group('gesperrt ohne Plus', () {
    setUp(() => Plan.instance.value = Tier.free);

    testWidgets('Ursachenkette: nur der Knopf, kein Satz', (tester) async {
      final t = log.log.first;
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: CauseChainView(telegram: t, log: log.log),
          ),
        ),
      );
      expect(find.text('Ursachenkette zeigen · Plus'), findsOneWidget);
      expect(find.textContaining('kam von'), findsNothing);
    });

    testWidgets('Detailblatt ohne Kontext: gesperrt der Hinweis, mit Plus die Verweise', (tester) async {
      // Allein auf dem Bus: gesperrt der Hinweis auf die Stufe; mit Plus „ruhig auf dem Bus“
      // und der Weg zu „Wer hat geschaltet?“, denn genau das ist das Licht, das von selbst anging.
      final lone = [_t(0, '1.1.1', '5/5/5', 1), _t(600000, '1.1.2', '5/5/6', 1)];
      final quiet = _LiveLog()..addAll(lone);
      addTearDown(quiet.dispose);
      Future<void> pump() => pumpWindow(
        tester,
        Scaffold(
          body: TelegramDetails(
            telegram: lone.first,
            tunnel: null,
            history: [lone.first],
            around: quiet.log,
            aroundLog: quiet,
          ),
        ),
        const Size(600, 3000),
      );
      await pump();
      expect(find.text('Ursachenkette zeigen · Plus'), findsOneWidget);
      expect(find.text('Wer hat das geschaltet?'), findsNothing);
      Plan.instance.value = Tier.pro;
      await pump();
      expect(find.text('Ursachenkette'), findsOneWidget);
      expect(find.text('Davor und danach war es ruhig auf dem Bus.'), findsOneWidget);
      expect(find.text('Wer hat das geschaltet?'), findsOneWidget);
    });

    for (final (name, page) in [
      ('Szenen-Inspektor', (TelegramLog l) => SceneInspectorScreen(log: l)),
      ('Wer hat geschaltet?', (TelegramLog l) => WhoSwitchedScreen(log: l)),
      ('Reaktionszeiten', (TelegramLog l) => ReactionTimesScreen(log: l)),
    ]) {
      testWidgets('$name: Hinweis auf Plus statt Inhalt', (tester) async {
        await pumpWindow(tester, page(log), phoneWindow);
        expect(find.text('Plus ansehen'), findsOneWidget);
        expect(find.byType(ChoiceChip), findsNothing);
      });
    }
  });

  testWidgets('Detailblatt einer Szenenadresse: Info und beide Verweise', (tester) async {
    await pumpWindow(
      tester,
      Scaffold(
        body: TelegramDetails(
          telegram: log.log.first,
          tunnel: null,
          history: [log.log.first],
          around: log.log,
          aroundLog: log,
        ),
      ),
      const Size(600, 3000),
    );
    expect(find.text('Szene untersuchen'), findsOneWidget);
    expect(find.text('Wer hat das geschaltet?'), findsOneWidget);
    await tester.tap(find.byTooltip('Wie die Ursachenkette entsteht'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Auslöser: ein Telegramm bis 1,5 s davor'), findsOneWidget);
  });

  testWidgets('Szenen-Inspektor: Adressliste, dann Szene mit Abweichung', (tester) async {
    await pumpWindow(tester, SceneInspectorScreen(log: log), phoneWindow);
    expect(find.text('Szene Wohnen'), findsOneWidget);
    expect(find.textContaining('2 Aufrufe im Mitschnitt'), findsOneWidget);
    await tester.tap(find.text('Szene Wohnen'));
    await tester.pumpAndSettle();
    expect(find.text('Szene 2'), findsOneWidget);
    expect(find.text('2 Aufrufe'), findsOneWidget);
    expect(find.text('Die Aufrufe endeten nicht immer gleich.'), findsOneWidget);
    expect(find.text('bei 1 von 2 Aufrufen'), findsWidgets);
  });

  testWidgets('Wer hat geschaltet: nach Auslöser gruppiert, Nachtfilter', (tester) async {
    await pumpWindow(tester, WhoSwitchedScreen(log: log, address: _ga('1/1/9')), phoneWindow);
    expect(find.text('über 1.1.150 Logikmodul'), findsOneWidget);
    expect(find.text('Flur Präsenz · 8/0/0'), findsOneWidget);
    // Die zweite Karte liegt auf dem Telefon unter der ersten.
    await tester.scrollUntilVisible(find.text('ohne Auslöser davor'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('ohne Auslöser davor'), findsOneWidget);
    await tester.scrollUntilVisible(find.textContaining('Nur nachts'), -200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.textContaining('Nur nachts'));
    await tester.pumpAndSettle();
    expect(find.text('ohne Auslöser davor', skipOffstage: false), findsNothing);
    expect(find.text('2-mal'), findsOneWidget);
  });

  testWidgets('Wer hat geschaltet: leerer Filter bietet den Weg zurück', (tester) async {
    await pumpWindow(tester, WhoSwitchedScreen(log: log, address: _ga('1/1/9')), phoneWindow);
    await tester.tap(find.textContaining('Nur nachts'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterChip, 'Aus'));
    await tester.pumpAndSettle();
    expect(find.text('Kein Schalten passt zum Filter.'), findsOneWidget);
    await tester.tap(find.text('Filter zurücksetzen'));
    await tester.pumpAndSettle();
    // Die zweite Karte liegt auf dem Telefon unter der ersten.
    await tester.scrollUntilVisible(find.text('ohne Auslöser davor'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('ohne Auslöser davor'), findsOneWidget);
    expect(find.text('über 1.1.150 Logikmodul', skipOffstage: false), findsOneWidget);
  });

  testWidgets('Wer hat geschaltet: „Alle zeigen“ bleibt beim Auslöser, wenn der Filter umsortiert', (tester) async {
    // Tagsüber 8-mal der Taster (ohne Auslöser), nachts 6-mal die Logik nach der Präsenz:
    // erst steht der Taster oben, mit dem Nachtfilter die Logik.
    final noon = DateTime(2026, 11, 20, 12);
    final busy = _LiveLog()
      ..addAll([
        for (var i = 0; i < 6; i++) ...[
          _t(i * 60000, '1.1.60', '8/0/0', 1),
          _t(i * 60000 + 300, '1.1.150', '1/1/9', 1),
        ],
        for (var i = 0; i < 8; i++) _t(i * 60000, '1.1.70', '1/1/9', 0, at: noon),
      ]);
    addTearDown(busy.dispose);
    await pumpWindow(tester, WhoSwitchedScreen(log: busy, address: _ga('1/1/9')), const Size(390, 3000));
    expect(find.text('Alle 8 zeigen'), findsOneWidget);
    await tester.tap(find.text('Alle 6 zeigen'));
    await tester.pumpAndSettle();
    expect(find.text('Alle 6 zeigen'), findsNothing);
    await tester.tap(find.textContaining('Nur nachts'));
    await tester.pumpAndSettle();
    // Die Logik steht jetzt oben und ist weiter aufgeklappt.
    expect(find.text('über 1.1.150 Logikmodul'), findsOneWidget);
    expect(find.text('Alle 6 zeigen'), findsNothing);
    expect(find.textContaining('Alle '), findsNothing);
  });

  testWidgets('Wer hat geschaltet: 7 Tage ohne Treffer empfiehlt keinen längeren Zeitraum', (tester) async {
    final at = DateTime.now().subtract(const Duration(hours: 1));
    final empty = _LiveLog();
    addTearDown(empty.dispose);
    final week = _Reader({DateTime(at.year, at.month, at.day): const []});
    await pumpWindow(tester, WhoSwitchedScreen(log: empty, address: _ga('1/1/9'), history: week), phoneWindow);
    expect(find.textContaining('längeren Zeitraum'), findsOneWidget);
    await tester.tap(find.text('7 Tage'));
    await tester.pumpAndSettle();
    expect(find.text('Schalte einmal, um es hier zu sehen.'), findsOneWidget);
    expect(find.textContaining('längeren Zeitraum'), findsNothing);
  });

  testWidgets('Zeitraum während des Lesens gewechselt: der alte Verlauf überschreibt den Mitschnitt nicht', (
    tester,
  ) async {
    final at = DateTime.now().subtract(const Duration(hours: 1));
    final gate = Completer<void>();
    final week = _Reader({
      DateTime(at.year, at.month, at.day): [_t(0, '1.1.99', '1/1/9', 1, at: at)],
    }, gate: gate.future);
    await pumpWindow(tester, WhoSwitchedScreen(log: log, address: _ga('1/1/9'), history: week), phoneWindow);
    await tester.tap(find.text('7 Tage'));
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await tester.tap(find.text('Mitschnitt'));
    await tester.pump();
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.text('über 1.1.150 Logikmodul'), findsOneWidget);
    expect(find.text('1.1.99'), findsNothing);
  });

  testWidgets('Verlauf nicht lesbar: Hinweis mit „Erneut versuchen“, der zweite Versuch gelingt', (tester) async {
    final at = DateTime.now().subtract(const Duration(hours: 1));
    final empty = _LiveLog();
    addTearDown(empty.dispose);
    final week = _Reader({
      DateTime(at.year, at.month, at.day): [
        // Twice: a trigger seen only once counts as chance.
        _t(0, '1.1.60', '8/0/0', 1, at: at),
        _t(300, '1.1.150', '1/1/9', 1, at: at),
        _t(60000, '1.1.60', '8/0/0', 1, at: at),
        _t(60300, '1.1.150', '1/1/9', 1, at: at),
      ],
    }, failures: 1);
    await pumpWindow(tester, WhoSwitchedScreen(log: empty, address: _ga('1/1/9'), history: week), phoneWindow);
    await tester.tap(find.text('7 Tage'));
    await tester.pumpAndSettle();
    expect(find.text('Der Langzeitverlauf ließ sich nicht lesen.'), findsOneWidget);
    await tester.tap(find.text('Erneut versuchen'));
    await tester.pumpAndSettle();
    expect(find.text('Der Langzeitverlauf ließ sich nicht lesen.'), findsNothing);
    expect(find.text('über 1.1.150 Logikmodul'), findsOneWidget);
  });

  testWidgets('Zeitangabe: heute nur die Uhrzeit, gestern „gestern“, älter mit Datum', (tester) async {
    await tester.pumpWidget(_app(const SizedBox.shrink()));
    final now = DateTime(2026, 11, 29, 10);
    expect(causeWhen(DateTime(2026, 11, 29, 8, 5), now: now), '08:05');
    expect(causeWhen(DateTime(2026, 11, 28, 23, 40), now: now), 'gestern 23:40');
    expect(causeWhen(DateTime(2026, 11, 28, 23, 40, 5, 120), now: now, exact: true), 'gestern 23:40:05.120');
    expect(causeWhen(DateTime(2026, 11, 20, 7), now: now), '20.11.2026 07:00');
  });

  testWidgets('Szenen-Inspektor: Lernen zählt in der Adressliste nicht als Aufruf', (tester) async {
    log.addAll([_t(90000, '1.1.200', '0/0/1', 0x81, small: false)]);
    await pumpWindow(tester, SceneInspectorScreen(log: log), phoneWindow);
    expect(find.textContaining('2 Aufrufe im Mitschnitt'), findsOneWidget);
    await tester.tap(find.text('Szene Wohnen'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1-mal gelernt'), findsOneWidget);
  });

  testWidgets('Wer hat geschaltet: 7 Tage liest den Verlauf Tag für Tag', (tester) async {
    // Vor einer Stunde: liegt sicher in der Woche, auch kurz nach Mitternacht.
    final at = DateTime.now().subtract(const Duration(hours: 1));
    final day = DateTime(at.year, at.month, at.day);
    final week = _Reader({
      // Twice: a trigger seen only once counts as chance.
      day: [
        _t(0, '1.1.60', '8/0/0', 1, at: at),
        _t(300, '1.1.150', '1/1/9', 1, at: at),
        _t(60000, '1.1.60', '8/0/0', 1, at: at),
        _t(60300, '1.1.150', '1/1/9', 1, at: at),
      ],
    });
    final empty = _LiveLog();
    addTearDown(empty.dispose);
    await pumpWindow(tester, WhoSwitchedScreen(log: empty, address: _ga('1/1/9'), history: week), phoneWindow);
    expect(find.text('In diesem Zeitraum hat niemand auf die Adresse geschrieben.'), findsOneWidget);
    await tester.tap(find.text('7 Tage'));
    await tester.pumpAndSettle();
    expect(week.read, 1);
    expect(find.text('über 1.1.150 Logikmodul'), findsOneWidget);
  });

  testWidgets('Reaktionszeiten: Zeitraum ohne Verlauf sagt es', (tester) async {
    await pumpWindow(tester, ReactionTimesScreen(log: log, history: _Reader({})), phoneWindow);
    await tester.tap(find.text('24 Stunden'));
    await tester.pumpAndSettle();
    expect(find.textContaining('keinen Langzeitverlauf'), findsOneWidget);
  });

  testWidgets('Aufzeichnung und Demo-Haus: kein Zeitraum aus dem Verlauf der Anlage', (tester) async {
    final recording = TelegramLog()..addAll(_traffic());
    addTearDown(recording.dispose);
    final week = _Reader({});
    for (final screen in [
      WhoSwitchedScreen(log: recording, address: _ga('1/1/9'), history: week),
      SceneInspectorScreen(log: recording, address: _ga('0/0/1'), history: week),
      ReactionTimesScreen(log: recording, history: week),
    ]) {
      await pumpWindow(tester, screen, phoneWindow);
      expect(find.text('7 Tage'), findsNothing, reason: '${screen.runtimeType}');
      expect(find.text('24 Stunden'), findsNothing, reason: '${screen.runtimeType}');
    }
    DemoTunnel.active = true;
    addTearDown(() => DemoTunnel.active = false);
    await pumpWindow(tester, WhoSwitchedScreen(log: log, address: _ga('1/1/9'), history: week), phoneWindow);
    expect(find.text('7 Tage'), findsNothing);
    expect(week.read, 0);
  });

  testWidgets('Werkzeuge: alle an Plus gebunden, nur „Wer hat geschaltet?“ ohne Expertenmodus', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = CatalogStore.instance..beginDemo(demoCatalog());
    final tunnel = DemoTunnel();
    await tunnel.connect();
    await tester.pumpWidget(_app(MonitorScreen(tunnel: tunnel)));
    await tester.pump(const Duration(seconds: 1));
    final tools = {for (final t in ToolShell.instance.menu!().tools) t.title: t};
    ToolEntry tool(String title) => tools[title]!;
    expect(tool('Reaktionszeiten').feature, Feature.causeChain);
    expect(tool('Reaktionszeiten').expertOnly, isTrue);
    expect(tool('Szenen-Inspektor').feature, Feature.causeChain);
    expect(tool('Szenen-Inspektor').expertOnly, isTrue);
    expect(tool('Wer hat geschaltet?').feature, Feature.causeChain);
    expect(tool('Wer hat geschaltet?').expertOnly, isFalse);
    for (final t in ['Reaktionszeiten', 'Szenen-Inspektor', 'Wer hat geschaltet?']) {
      expect(tool(t).group, ToolGroup.analyze);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tunnel.disconnect();
    tunnel.dispose();
    store.endDemo();
  });
}

/// The live capture of the own installation: the long-term history belongs to it.
class _LiveLog extends TelegramLog {
  @override
  bool get live => true;
}

class _Reader implements HistoryReader {
  @override
  Future<Coverage> coverage(DateTime from, DateTime to) async => Coverage.unknown;

  _Reader(this.byDay, {this.gate, this.failures = 0});

  final Map<DateTime, List<Telegram>> byDay;
  int read = 0;

  /// Reading a day waits for it: a scan that is still running.
  final Future<void>? gate;

  /// The first [failures] reads throw.
  int failures;

  @override
  Future<List<HistoryDay>> days() async => [for (final d in byDay.keys) HistoryDay(d, 'history/$d', 0)];

  @override
  Future<List<Telegram>> telegrams(HistoryDay day) async {
    read++;
    if (gate case final g?) await g;
    if (failures > 0) {
      failures--;
      throw StateError('not readable');
    }
    return byDay[day.date] ?? const [];
  }
}
