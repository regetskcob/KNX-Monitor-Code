import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:knx_monitor/ui/common.dart';
import 'package:material_ui/material_ui.dart';

import 'window.dart';

void main() {
  testWidgets('Warten auf den Server lässt sich abbrechen', (tester) async {
    final never = Completer<int>();
    int? result = -1;
    var finished = false;
    await pumpWindow(
      tester,
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              result = await withCancelableProgress(context, 'Lädt vom Server …', () => never.future);
              finished = true;
            },
            child: const Text('los'),
          ),
        ),
      ),
      phoneWindow,
    );
    await tester.tap(find.text('los'));
    await tester.pump();
    expect(find.text('Lädt vom Server …'), findsOneWidget);
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expect(find.text('Lädt vom Server …'), findsNothing);
    expect(finished, isTrue);
    expect(result, isNull);
    // A late result is dropped quietly.
    never.complete(3);
    await tester.pump();
    expect(result, isNull);
  });

  testWidgets('ohne Abbrechen kommt das Ergebnis, der Dialog schließt', (tester) async {
    final work = Completer<int>();
    int? result;
    await pumpWindow(
      tester,
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => result = await withCancelableProgress(context, 'Lädt …', () => work.future),
            child: const Text('los'),
          ),
        ),
      ),
      phoneWindow,
    );
    await tester.tap(find.text('los'));
    await tester.pump();
    work.complete(7);
    await tester.pumpAndSettle();
    expect(result, 7);
    expect(find.text('Lädt …'), findsNothing);
  });

  testWidgets('Fehler schon beim Start schließt den Dialog und kommt beim Aufrufer an', (tester) async {
    Object? error;
    await pumpWindow(
      tester,
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              try {
                await withCancelableProgress<int>(context, 'Lädt …', () => throw StateError('kaputt'));
              } on StateError catch (e) {
                error = e;
              }
            },
            child: const Text('los'),
          ),
        ),
      ),
      phoneWindow,
    );
    await tester.tap(find.text('los'));
    await tester.pumpAndSettle();
    expect(find.text('Lädt …'), findsNothing);
    expect(error, isA<StateError>());
  });
}
