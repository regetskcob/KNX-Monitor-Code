import 'dart:ui' show Tristate;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:knx_monitor/catalog_store.dart';
import 'package:knx_monitor/knx/group_catalog.dart';
import 'package:knx_monitor/model/watch_rules.dart';
import 'package:knx_monitor/theme/app_icons.dart';
import 'package:knx_monitor/ui/sender_watch.dart';
import 'package:knx_monitor/ui/watch_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'window.dart';

void main() {
  final rules = WatchRules.instance;
  tearDown(() => rules.value = const []);

  List<WatchRule> some(int n) => [for (var i = 0; i < n; i++) WatchRule(id: 'r$i', address: 0x0800 + i)];

  Finder rule(String address) => find.textContaining(RegExp('^$address'), findRichText: true);

  testWidgets('breites Fenster: Wächter in Spalten, spaltenweise von oben nach unten', (tester) async {
    rules.value = some(9);
    await pumpWindow(tester, const WatchScreen(), wideWindow);
    final columns = columnsOf(tester, find.byType(Switch)).toList()..sort();
    expect(columns, hasLength(3));
    expect(columns.last, greaterThan(wideWindow.width / 2));
    // Der zweite steht unter dem ersten, der vierte beginnt die nächste Spalte.
    final first = tester.getTopLeft(rule('1/0/0'));
    expect(tester.getTopLeft(rule('1/0/1')).dx, first.dx);
    expect(tester.getTopLeft(rule('1/0/1')).dy, greaterThan(first.dy));
    expect(tester.getTopLeft(rule('1/0/3')).dy, first.dy);
    expect(tester.getTopLeft(rule('1/0/3')).dx, greaterThan(first.dx));
  });

  testWidgets('breites Fenster: ein einzelner Wächter wird nicht über die Breite gezogen', (tester) async {
    rules.value = some(1);
    await pumpWindow(tester, const WatchScreen(), wideWindow);
    expect(tester.getTopLeft(find.byType(Switch)).dx, lessThan(wideWindow.width / 2));
  });

  testWidgets('Telefon und schmales Fenster: eine Liste, auch bei doppelter Schrift ohne Überlauf', (tester) async {
    rules.value = some(9);
    for (final scale in [1.0, 2.0]) {
      await pumpWindow(tester, const WatchScreen(), phoneWindow, textScale: scale);
      expect(columnsOf(tester, find.byType(Switch)), hasLength(1), reason: 'Schrift $scale');
    }
    await pumpWindow(tester, const WatchScreen(), const Size(800, 1000));
    expect(columnsOf(tester, find.byType(Switch)), hasLength(1));
    await pumpWindow(tester, const WatchScreen(), wideWindow, textScale: 2);
  });

  testWidgets('Glocke: Wächter entfernen bietet Rückgängig, Zustand über Symbol und Semantik', (tester) async {
    SharedPreferences.setMockInitialValues({});
    rules.value = some(2);
    await pumpWindow(tester, const Scaffold(body: WatchBell(address: 0x0800)), phoneWindow);
    expect(find.byIcon(AppIcons.watch), findsOneWidget);
    expect(tester.getSemantics(find.byType(IconButton)).flagsCollection.isSelected, Tristate.isTrue);
    await tester.tap(find.byType(IconButton));
    await tester.pumpAndSettle();
    expect(rules.forAddress(0x0800), isNull);
    expect(find.byIcon(AppIcons.watchNone), findsOneWidget);
    expect(find.text('Rückgängig'), findsOneWidget);
    await tester.tap(find.text('Rückgängig'));
    await tester.pump();
    // Back at its old place, with the same id.
    expect(rules.value.first.id, 'r0');
    expect(rules.value, hasLength(2));
  });

  testWidgets('Rückgängig nach neuem Wächter auf derselben Adresse legt keinen zweiten an', (tester) async {
    SharedPreferences.setMockInitialValues({});
    rules.value = some(1);
    await pumpWindow(tester, const Scaffold(body: WatchBell(address: 0x0800)), phoneWindow);
    await tester.tap(find.byType(IconButton));
    await tester.pumpAndSettle();
    expect(rules.value, isEmpty);
    // Set up again elsewhere (another screen) while the message still offers undo.
    await tester.runAsync(() => rules.add(const WatchRule(id: 'neu', address: 0x0800)));
    await tester.pump();
    await tester.tap(find.text('Rückgängig'));
    await tester.pump();
    expect(rules.value.single.id, 'neu');
  });

  testWidgets('ohne Wächter bleibt die Erklärung eine Lesespalte', (tester) async {
    await pumpWindow(tester, const WatchScreen(), wideWindow);
    expect(tester.getSize(find.byType(ListView)).width, lessThan(wideWindow.width / 2 + 100));
  });

  group('neue Sender', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));
    tearDown(() => CatalogStore.instance.catalog = GroupCatalog.empty);

    testWidgets('Vorlage nur ohne Wächter auf neue Sender; Zeile ohne Überlauf', (tester) async {
      rules.value = some(1);
      await pumpWindow(tester, const WatchScreen(), phoneWindow);
      expect(find.text('Neue Sender melden'), findsOneWidget);
      rules.value = [
        const WatchRule.newSenders(id: 'n', known: {0x1201, 0x1202}, title: 'Neue Sender'),
        ...some(1),
      ];
      for (final scale in [1.0, 2.0]) {
        await pumpWindow(tester, const WatchScreen(), phoneWindow, textScale: scale);
        expect(find.text('Neue Sender melden'), findsNothing);
        expect(find.text('Neue Sender'), findsOneWidget);
        expect(find.byTooltip('Bekannte Sender'), findsOneWidget);
      }
      await pumpWindow(tester, const WatchScreen(), wideWindow);
    });

    testWidgets('ohne Projekt und ohne gehörte Sender lässt sich nichts anlegen', (tester) async {
      CatalogStore.instance.catalog = GroupCatalog.empty;
      await pumpWindow(tester, const Scaffold(body: NewSenderWatchDialog(seen: {})), phoneWindow, textScale: 2);
      expect(find.textContaining('Kein Projekt geladen'), findsOneWidget);
      final create = tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Anlegen'));
      expect(create.onPressed, isNull);
    });

    testWidgets('mit gehörten Sendern: Grundstock übernehmen, Projektgeräte nicht doppelt', (tester) async {
      CatalogStore.instance.catalog = GroupCatalog(
        const {},
        devices: const {0x1101: DeviceInfo(address: 0x1101, name: 'Aktor')},
      );
      WatchRule? created;
      await pumpWindow(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async => created = await showDialog<WatchRule>(
                context: context,
                builder: (_) => const NewSenderWatchDialog(seen: {0x1101, 0x1201}),
              ),
              child: const Text('auf'),
            ),
          ),
        ),
        phoneWindow,
      );
      await tester.tap(find.text('auf'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Kein Projekt'), findsNothing);
      expect(find.text('1 Sender seit dem Verbinden'), findsOneWidget);
      // Mit Projekt ist die Übernahme aus; einschalten, dann anlegen.
      await tester.tap(find.byType(Switch).first);
      await tester.pump();
      await tester.tap(find.text('Anlegen'));
      await tester.pumpAndSettle();
      expect(created!.watchesSenders, isTrue);
      expect(created!.known, {0x1201});
    });

    testWidgets('bekannte Sender: entfernen und aktuelle übernehmen', (tester) async {
      rules.value = [
        const WatchRule.newSenders(id: 'n', known: {0x1201, 0x1202}, title: 'Neue Sender'),
      ];
      await pumpWindow(tester, Scaffold(body: KnownSendersDialog(seenSenders: () => {0x1203})), phoneWindow);
      expect(find.text('1.2.1'), findsOneWidget);
      await tester.tap(find.byTooltip('Nicht mehr als bekannt führen: 1.2.1'));
      await tester.pumpAndSettle();
      expect(find.text('1.2.1'), findsNothing);
      expect(rules.senderRule!.known, {0x1202});
      // The row stays with a way back.
      expect(find.text('1.2.1 nicht mehr bekannt'), findsOneWidget);
      await tester.tap(find.text('Rückgängig'));
      await tester.pumpAndSettle();
      expect(rules.senderRule!.known, {0x1201, 0x1202});
      expect(find.text('1.2.1'), findsOneWidget);
      await tester.tap(find.byTooltip('Nicht mehr als bekannt führen: 1.2.1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Aktuelle Sender übernehmen'));
      await tester.pumpAndSettle();
      expect(rules.senderRule!.known, {0x1202, 0x1203});
      expect(find.text('1.2.3'), findsOneWidget);
    });
  });
}
