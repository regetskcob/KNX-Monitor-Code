import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:knx_monitor/l10n/delegates.dart';
import 'package:knx_monitor/catalog_store.dart';
import 'package:knx_monitor/knx/group_catalog.dart';
import 'package:knx_monitor/knx/telegram.dart';
import 'package:knx_monitor/l10n/locale_controller.dart';
import 'package:knx_monitor/model/acknowledgement.dart';
import 'package:knx_monitor/model/analysis.dart';
import 'package:knx_monitor/model/annotation.dart';
import 'package:knx_monitor/model/recording.dart';
import 'package:knx_monitor/model/telegram_log.dart';
import 'package:knx_monitor/platform/storage.dart';
import 'package:knx_monitor/theme/app_theme.dart';
import 'package:knx_monitor/ui/acknowledge.dart';
import 'package:knx_monitor/ui/annotations.dart';
import 'package:knx_monitor/ui/details_sheet.dart';
import 'package:knx_monitor/ui/findings_screen.dart';
import 'package:knx_monitor/ui/project_check_screen.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'memory_storage.dart';

// Acknowledging hints as OK: telegram details, project check, findings of a package.
//
// With ACK_SHOTS=<folder> the tests also write each screen as PNG (phone and desktop, light and
// dark) for a visual check; without it nothing is written.
void main() {
  final status = parseGroup('1/4/2')!;
  final aktor = parseIndividual('1.1.5')!;
  final binary = parseIndividual('1.1.120')!;
  final when = DateTime(2026, 11, 30, 9, 15);
  final shots = Platform.environment['ACK_SHOTS'];

  setUpAll(() async {
    const fonts = {
      'Literata': ['Literata-Light.ttf', 'Literata-SemiBold.ttf'],
      'MonaSans': ['MonaSans-Regular.ttf', 'MonaSans-Medium.ttf', 'MonaSans-SemiBold.ttf'],
      'MonaspaceArgon': ['MonaspaceArgon-Regular.otf', 'MonaspaceArgon-SemiBold.otf'],
      'MaterialSymbolsSharp': ['MaterialSymbolsSharp-300.ttf'],
    };
    for (final entry in fonts.entries) {
      final loader = FontLoader('packages/horizont/${entry.key}');
      for (final file in entry.value) {
        loader.addFont(rootBundle.load('packages/horizont/fonts/$file'));
      }
      await loader.load();
    }
  });

  late MemoryStorage storage;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'Busclear',
      packageName: 'de.busclear',
      version: '1.13.1',
      buildNumber: '39',
      buildSignature: '',
    );
    storage = MemoryStorage();
    AppStorage.instance = storage;
    AnnotationStore.instance
      ..debugReset()
      ..storage = () => storage;
    CatalogStore.instance.catalog = GroupCatalog(
      {
        status: GroupInfo(
          address: status,
          name: 'Licht Wohnzimmer Status',
          links: [GroupLink(device: aktor, text: 'Kanal A', flags: const ComFlags(write: true))],
        ),
      },
      devices: {
        aktor: DeviceInfo(address: aktor, name: 'Schaltaktor 8-fach'),
        binary: DeviceInfo(address: binary, name: 'MDT Binäreingang 2-fach'),
      },
    );
  });
  tearDown(() => CatalogStore.instance.catalog = GroupCatalog.empty);

  final key = GlobalKey();

  Future<void> pump(
    WidgetTester tester,
    Widget home, {
    Size size = const Size(400, 1600),
    Brightness brightness = Brightness.light,
    Locale locale = const Locale('de'),
  }) async {
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: brightness == Brightness.light ? AppTheme.light() : AppTheme.dark(),
          locale: locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: appLocalizationsDelegates,
          home: home,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> shoot(WidgetTester tester, String name) async {
    if (shots == null) return;
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      File('$shots/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  Future<void> confirmReason(WidgetTester tester, String reason) async {
    await tester.enterText(find.byType(TextField).last, reason);
    await tester.tap(find.text(s.ackConfirm).last);
    await tester.pumpAndSettle();
  }

  group('dialog', () {
    testWidgets('reason is required, cancel stores nothing, primary button on the right', (tester) async {
      String? result = 'unset';
      await pump(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async => result = await askAckReason(context, hint: 'Ohne Sender', subject: '1/4/2'),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text(s.ackDialogTitle), findsOneWidget);
      expect(find.text('1/4/2'), findsOneWidget);
      expect(tester.getCenter(find.text(s.ackConfirm)).dx, greaterThan(tester.getCenter(find.text(s.commonCancel)).dx));
      await shoot(tester, 'dialog_phone_light');

      await tester.tap(find.text(s.ackConfirm));
      await tester.pumpAndSettle();
      expect(find.text(s.ackReasonRequired), findsOneWidget);
      await tester.tap(find.text(s.commonCancel));
      await tester.pumpAndSettle();
      expect(result, isNull);

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await confirmReason(tester, '  Rückmeldung kommt von der Visu  ');
      expect(result, 'Rückmeldung kommt von der Visu');
    });
  });

  group('telegram details', () {
    final t = Telegram(
      time: when,
      source: aktor,
      destination: status,
      type: TelegramType.write,
      data: Uint8List.fromList([1, 2]),
      isSmall: false,
    );

    for (final (name, size) in [('phone', const Size(390, 1600)), ('desktop', const Size(900, 1600))]) {
      for (final brightness in Brightness.values) {
        testWidgets('acknowledge and withdraw ($name, ${brightness.name})', (tester) async {
          await pump(
            tester,
            Scaffold(
              body: TelegramDetails(
                telegram: t,
                tunnel: null,
                history: [t],
                issues: const [TelegramIssue.repeated, TelegramIssue.sizeMismatch],
              ),
            ),
            size: size,
            brightness: brightness,
          );
          expect(find.byType(HintAckButton), findsNWidgets(2));
          await shoot(tester, 'details_${name}_${brightness.name}_open');

          await tester.tap(find.byType(HintAckButton).last);
          await tester.pumpAndSettle();
          await confirmReason(tester, 'Gerät meldet absichtlich 2 Byte');
          expect(
            AnnotationStore.instance.acknowledgements.of(HintKind.sizeMismatch, group: status)?.reason,
            'Gerät meldet absichtlich 2 Byte',
          );
          // One hint left open, the acknowledged one in the closed group.
          expect(find.byType(HintAckButton), findsOneWidget);
          expect(find.text(s.ackGroupTitle), findsOneWidget);
          expect(find.byType(HintAckTile), findsNothing);
          await tester.tap(find.text(s.ackGroupTitle));
          await tester.pumpAndSettle();
          expect(find.text('Gerät meldet absichtlich 2 Byte'), findsOneWidget);
          await shoot(tester, 'details_${name}_${brightness.name}_acknowledged');

          await tester.tap(find.text(s.ackWithdraw));
          await tester.pumpAndSettle();
          expect(AnnotationStore.instance.acknowledgementList, isEmpty);
          expect(find.byType(HintAckButton), findsNWidgets(2));
          expect(find.text(s.ackWithdrawn), findsOneWidget);
          // Undo puts it back.
          await tester.tap(find.text(s.commonUndo));
          await tester.pumpAndSettle();
          expect(AnnotationStore.instance.acknowledgementList, hasLength(1));
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('dormant acknowledgements of the address stay visible with who and when', (tester) async {
      await AnnotationStore.instance.acknowledge(
        Acknowledgement(
          id: 'a',
          kindName: HintKind.withoutSender.name,
          group: status,
          reason: 'Visu schreibt',
          time: when,
          by: 'Daniel',
        ),
      );
      await pump(
        tester,
        Scaffold(
          body: TelegramDetails(telegram: t, tunnel: null, history: [t]),
        ),
      );
      // No open hint: the group starts open.
      expect(find.text('Visu schreibt'), findsOneWidget);
      expect(find.text(s.ackMetaBy('Daniel', '30.11.2026')), findsOneWidget);
      expect(find.bySemanticsLabel('${s.ackWithdraw}: ${HintKind.withoutSender.label}'), findsOneWidget);
    });

    testWidgets('no acknowledging in someone else’s diagnostic package', (tester) async {
      final foreign = Recording(id: 'f', name: 'Fremd', started: when, ended: when, telegrams: [t], diagnostics: {});
      AnnotationScope.open(foreign);
      addTearDown(() => AnnotationScope.close(foreign));
      await pump(
        tester,
        Scaffold(
          body: TelegramDetails(telegram: t, tunnel: null, history: [t], issues: const [TelegramIssue.repeated]),
        ),
      );
      expect(find.byType(HintAckButton), findsNothing);
    });
  });

  group('project check', () {
    for (final (name, size) in [('phone', const Size(390, 3000)), ('desktop', const Size(1280, 2000))]) {
      for (final brightness in Brightness.values) {
        testWidgets('acknowledged rows move to the group ($name, ${brightness.name})', (tester) async {
          await pump(
            tester,
            ProjectCheckScreen(log: TelegramLog(), onFilter: (_) {}),
            size: size,
            brightness: brightness,
          );
          final summaryBefore = find.textContaining(RegExp(r'^\d+ Abweichung'));
          expect(summaryBefore, findsOneWidget);
          final before = tester.widget<Text>(summaryBefore).data!;
          expect(find.text('Rückmeldung ohne Ü-Flag'), findsOneWidget);

          // Device without links: acknowledge by device.
          await tester.tap(
            find.byWidgetPredicate((w) => w is HintAckButton && w.subject.contains('MDT Binäreingang 2-fach')),
          );
          await tester.pumpAndSettle();
          expect(find.textContaining('MDT Binäreingang 2-fach'), findsWidgets);
          await confirmReason(tester, 'Reserve für später');
          expect(AnnotationStore.instance.acknowledgements.covers(HintKind.deviceWithoutLinks, device: binary), isTrue);

          final after = tester.widget<Text>(find.textContaining(RegExp(r'^\d+ Abweichung'))).data!;
          expect(after, isNot(before));
          expect(find.textContaining(s.ackHintsCount(1)), findsOneWidget);
          expect(find.text(s.ackGroupTitle), findsOneWidget);
          await tester.scrollUntilVisible(find.text(s.ackGroupTitle), 300, scrollable: find.byType(Scrollable).first);
          await tester.pumpAndSettle();
          await tester.tap(find.text(s.ackGroupTitle));
          await tester.pumpAndSettle();
          expect(find.text('Reserve für später'), findsOneWidget);
          await shoot(tester, 'check_${name}_${brightness.name}');

          await tester.scrollUntilVisible(find.text(s.ackWithdraw), 300, scrollable: find.byType(Scrollable).first);
          await tester.pumpAndSettle();
          await tester.tap(find.text(s.ackWithdraw));
          await tester.pumpAndSettle();
          expect(find.text(s.ackGroupTitle), findsNothing);
          expect(tester.widget<Text>(find.textContaining(RegExp(r'^\d+ Abweichung'))).data, before);
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  group('findings', () {
    Recording package() => Recording(
      id: 'pkg',
      name: 'Diagnose Wohnzimmer',
      started: when,
      ended: when.add(const Duration(minutes: 5)),
      telegrams: const [],
      diagnostics: {
        'problem': 'Licht geht nachts an',
        'technical': {
          'connection': {'state': 'disconnected'},
          'app': {'mode': 'debug', 'version': '1.13.1'},
        },
      },
    );

    for (final (name, size) in [('phone', const Size(390, 1400)), ('desktop', const Size(1280, 1100))]) {
      for (final brightness in Brightness.values) {
        testWidgets('acknowledged per package ($name, ${brightness.name})', (tester) async {
          final r = package();
          addTearDown(() => AnnotationScope.close(r));
          await pump(
            tester,
            FindingsScreen(recording: r),
            size: size,
            brightness: brightness,
          );
          final open = find.byType(HintAckButton);
          final count = tester.widgetList(open).length;
          expect(count, greaterThan(1));

          await tester.tap(open.first);
          await tester.pumpAndSettle();
          await confirmReason(tester, 'Gateway war zum Test aus');
          expect(packageAcknowledgements(r).all.single.reason, 'Gateway war zum Test aus');
          // In the package, not in the installation.
          expect(AnnotationStore.instance.acknowledgementList, isEmpty);
          expect(find.byType(HintAckButton), findsNWidgets(count - 1));
          await tester.tap(find.text(s.ackGroupTitle));
          await tester.pumpAndSettle();
          await shoot(tester, 'findings_${name}_${brightness.name}');

          await tester.tap(find.text(s.ackWithdraw));
          await tester.pumpAndSettle();
          expect(packageAcknowledgements(r).isEmpty, isTrue);
          expect(find.byType(HintAckButton), findsNWidgets(count));
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  testWidgets('English texts and large text without overflow', (tester) async {
    await AnnotationStore.instance.acknowledge(
      Acknowledgement.now(
        HintKind.statusWithoutTransmit,
        group: status,
        reason: 'Written by the visualisation',
        now: when,
      ),
    );
    LocaleController.instance.debugSetLocale(const Locale('en'));
    addTearDown(() => LocaleController.instance.debugSetLocale(const Locale('de')));
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pump(
      tester,
      ProjectCheckScreen(log: TelegramLog(), onFilter: (_) {}),
      size: const Size(360, 4000),
      locale: const Locale('en'),
    );
    await tester.scrollUntilVisible(find.text('Marked as OK'), 300, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Marked as OK'));
    await tester.pumpAndSettle();
    expect(find.text('Written by the visualisation'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await shoot(tester, 'check_phone_en_large');
  });
}
