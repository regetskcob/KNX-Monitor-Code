import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:knx_monitor/knx/busmon.dart';
import 'package:knx_monitor/knx/knx_tunnel.dart';
import 'package:knx_monitor/knx/shared_tunnel.dart';
import 'package:knx_monitor/l10n/app_localizations.dart';
import 'package:knx_monitor/l10n/delegates.dart';
import 'package:knx_monitor/theme/app_theme.dart';
import 'package:knx_monitor/ui/busmonitor_screen.dart';
import 'package:knx_monitor/ui/desktop_commands.dart';
import 'package:material_ui/material_ui.dart';

/// Box with the KNX HAT in bus monitor mode: the server delivers the raw frames.
class _HatTunnel extends SharedTunnel {
  _HatTunnel() {
    status.value = {
      'config': {'mode': 'hat', 'hatBusmonitor': true},
    };
    state.value = TunnelState.connected;
  }

  // Closed at the end of the test.
  // ignore: close_sinks
  final controller = StreamController<BusmonFrame>.broadcast();

  @override
  Stream<BusmonFrame> get busmon => controller.stream;
}

/// Standard frame 1.1.5 → 1/2/3 with a correct checksum.
BusmonFrame _data() {
  final body = [0xBC, 0x11, 0x05, 0x0A, 0x03, 0xE1, 0x00, 0x81];
  return BusmonFrame.fromRaw(
    Uint8List.fromList([...body, ~body.fold<int>(0, (a, b) => a ^ b) & 0xFF]),
    time: DateTime(2026, 11, 7),
  );
}

Future<void> _control(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
}

void main() {
  testWidgets('Busmonitor: Leertaste pausiert, Strg+K leert, Befehle nur für den Screen vorne', (tester) async {
    final tunnel = _HatTunnel();
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        theme: AppTheme.light(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('de'),
        home: BusMonitorScreen(monitor: tunnel),
      ),
    );
    await tester.pump();
    tunnel.controller.add(_data());
    await tester.pump(const Duration(milliseconds: 100));

    // The menu bar sees the bus monitor's commands; it has no search.
    var current = DesktopCommands.instance.current;
    expect(current.clear, isNotNull);
    expect(current.export, isNotNull);
    expect(current.search, isNull);

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(find.byTooltip('Fortsetzen'), findsOneWidget);
    expect(DesktopCommands.instance.current.paused, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(find.byTooltip('Anzeige pausieren'), findsOneWidget);

    await _control(tester, LogicalKeyboardKey.keyK);
    await tester.pumpAndSettle();
    expect(find.text('1 Telegramm geleert'), findsOneWidget);

    // A page on top: the menu bar's commands are gone until it is closed again.
    unawaited(navigator.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold())));
    await tester.pumpAndSettle();
    current = DesktopCommands.instance.current;
    expect(current.clear, isNull);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(DesktopCommands.instance.current.clear, isNotNull);

    await tester.pumpWidget(const SizedBox.shrink());
    expect(DesktopCommands.instance.current.clear, isNull);
    await tunnel.controller.close();
  });

  group('Menüleiste', () {
    Widget app(Widget home) => MaterialApp(
      theme: AppTheme.light(),
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('de'),
      home: home,
    );

    List<PlatformMenuItem> itemsOf(PlatformMenuItem menu) => [
      for (final m in (menu as PlatformMenu).menus)
        if (m is PlatformMenuItemGroup) ...m.members else m,
    ];

    PlatformMenuItem item(String menu, String label) {
      final m = AppMenuBar.appMenus().firstWhere((m) => m.label == menu);
      return itemsOf(m).firstWhere((i) => i.label == label);
    }

    testWidgets('Neuaufbau mit gleichen Befehlen meldet nichts, der Menüpunkt ruft den neuesten', (tester) async {
      var cleared = 0;
      var notified = 0;
      void listener() => notified++;
      DesktopCommands.instance.addListener(listener);
      addTearDown(() => DesktopCommands.instance.removeListener(listener));

      Future<void> show(DeskActions actions) async {
        await tester.pumpWidget(app(DeskCommandScope(actions: actions, child: const SizedBox())));
        await tester.pump();
      }

      await show(DeskActions(clear: () {}));
      notified = 0;
      // A busy screen rebuilds with new closures many times a second.
      for (var i = 0; i < 20; i++) {
        await show(DeskActions(clear: () => cleared = i));
      }
      expect(notified, 0);
      item('Monitor', 'Monitor leeren').onSelected!();
      expect(cleared, 19);

      // Something the menu shows changes: one notification.
      await show(DeskActions(clear: () {}, export: () {}));
      expect(notified, 1);
      await show(DeskActions(clear: () {}, export: () {}, paused: true));
      expect(notified, 2);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('Standardmenüs bleiben: Bearbeiten, Darstellung, Fenster, Hilfe', (tester) async {
      await tester.pumpWidget(app(const SizedBox()));
      expect(AppMenuBar.appMenus().map((m) => m.label).skip(1), [
        'Bearbeiten',
        'Monitor',
        'Darstellung',
        'Fenster',
        'Hilfe',
      ]);
      expect(itemsOf(AppMenuBar.appMenus()[1]).map((i) => i.label), [
        'Widerrufen',
        'Wiederholen',
        'Ausschneiden',
        'Kopieren',
        'Einsetzen',
        'Alles auswählen',
      ]);
    });

    testWidgets('Bearbeiten wirkt auf das Textfeld im Fokus', (tester) async {
      final controller = TextEditingController(text: 'Küche Licht');
      addTearDown(controller.dispose);
      await tester.pumpWidget(app(Scaffold(body: TextField(controller: controller, autofocus: true))));
      await tester.pump();
      expect(controller.selection.isCollapsed, isTrue);
      item('Bearbeiten', 'Alles auswählen').onSelected!();
      await tester.pump();
      expect(controller.selection, const TextSelection(baseOffset: 0, extentOffset: 11));
      // Without focus nothing happens and nothing throws.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      item('Bearbeiten', 'Kopieren').onSelected!();
    });
  });
}
