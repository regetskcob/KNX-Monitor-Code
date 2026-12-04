import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:knx/secure.dart';
import 'package:knx_monitor/knx/knx_tunnel.dart';
import 'package:knx_monitor/knx/secure/keyring.dart';
import 'package:knx_monitor/knx/secure/keyring_store.dart';
import 'package:knx_monitor/knx/secure/secure_repeats.dart';
import 'package:knx_monitor/knx/telegram.dart';
import 'package:knx_monitor/model/installation.dart';
import 'package:knx_monitor/model/telegram_log.dart';
import 'package:knx_monitor/platform/storage.dart';
import 'package:knx_monitor/platform/storage_io.dart';

/// A tunnel that confirms its own frames like the routing link does.
class _Loop extends KnxTunnel {
  _Loop() : super('loop') {
    tunnelAddress = 0x1101;
  }

  /// Confirmations held back, to be fed in by the test.
  final cons = <Uint8List>[];
  bool confirm = true;

  void frame(List<int> cemi) => receiveCemi(Uint8List.fromList(cemi));

  @override
  Future<void> transmit(Uint8List cemi) async {
    final con = Uint8List.fromList(cemi)..[0] = 0x2E;
    final i = 2 + con[1];
    con[i + 2] = 0x11;
    con[i + 3] = 0x01;
    cons.add(con);
    if (confirm) receiveCemi(Uint8List.fromList(con));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // A real secured telegram from 4.0.9 to 0/4/0 (xknx example), not repeated (control field 1
  // bit 5 set), and its repetition on the bus.
  final cemi = fromHex('29003ce0400904001103f110002446cfef4ac085e7092ab062b44d');
  final repetition = Uint8List.fromList(cemi)..[2] = cemi[2] & 0xDF;

  late KeyringStore keys;
  setUp(() async {
    final dir = await Directory.systemTemp.createTemp('secure_repeats');
    addTearDown(() => dir.delete(recursive: true));
    AppStorage.instance = IoStorage(dir);
    InstallationStore.instance.debugReset();
    final id = InstallationStore.instance.active.id;
    final keyring = Keyring.parse(File('test/resources/SecureTest.knxkeys').readAsStringSync(), 'test');
    FlutterSecureStorage.setMockInitialValues({'knx_keyring:$id': jsonEncode(keyring.toJson())});
    keys = KeyringStore.instance;
    await keys.reload();
    addTearDown(keys.clear);
    secureRepeats.clear();
  });

  test('a repetition of an accepted telegram counts as repeated, not as rejected', () async {
    final tunnel = _Loop();
    addTearDown(tunnel.dispose);
    final log = TelegramLog();
    final got = <Telegram>[];
    final sub = tunnel.telegrams.listen((t) {
      got.add(t);
      log.add(t);
    });
    addTearDown(sub.cancel);

    tunnel.frame(cemi);
    tunnel.frame(repetition);
    await Future<void>.delayed(Duration.zero);
    expect(keys.rejected.value, 0);
    expect(got, hasLength(2));
    expect(got.map((t) => t.data), [
      [116, 41, 41],
      [116, 41, 41],
    ]);
    expect(got.map((t) => t.repeated), [false, true]);
    expect(arrivedSecure(got.last), isTrue);
    expect(log.repeatedCount, 1);

    // The same frame again without the repeat flag is a replay.
    tunnel.frame(cemi);
    await Future<void>.delayed(Duration.zero);
    expect(keys.rejected.value, 1);
    expect(got, hasLength(2));
  });

  test('a repetition flag alone does not make an unknown sequence number valid', () async {
    final tunnel = _Loop();
    addTearDown(tunnel.dispose);
    final got = <Telegram>[];
    final sub = tunnel.telegrams.listen(got.add);
    addTearDown(sub.cancel);
    // Never accepted before: a repeated frame with a MAC that does not match.
    final forged = Uint8List.fromList(repetition)..[repetition.length - 1] ^= 0x01;
    tunnel.frame(forged);
    await Future<void>.delayed(Duration.zero);
    expect(keys.rejected.value, 1);
  });

  test('the confirmation of our own secured telegram is decrypted, not rejected', () async {
    final tunnel = _Loop();
    addTearDown(tunnel.dispose);
    final got = <Telegram>[];
    final sub = tunnel.telegrams.listen(got.add);
    addTearDown(sub.cancel);

    final ok = await tunnel.write(0x0400, data: [0x0C, 0x1A]);
    expect(ok, isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(keys.rejected.value, 0);
    expect(got.single.destination, 0x0400);
    expect(got.single.data, [0x0C, 0x1A]);
    // Sent encrypted: the frame on the bus is a secured one.
    expect(DataSecure.isSecure(tunnel.cons.single), isTrue);

    // A copy of our frame seen at another tap point (as L_Data.ind) is ours too.
    final ind = Uint8List.fromList(tunnel.cons.single)..[0] = 0x29;
    tunnel.frame(ind);
    await Future<void>.delayed(Duration.zero);
    expect(keys.rejected.value, 0);
    expect(got.last.data, [0x0C, 0x1A]);
  });

  test('an unknown confirmation never counts as rejected', () async {
    final tunnel = _Loop();
    addTearDown(tunnel.dispose);
    final con = Uint8List.fromList(cemi)..[0] = 0x2E;
    tunnel.frame(con);
    tunnel.frame(con);
    await Future<void>.delayed(Duration.zero);
    expect(keys.rejected.value, 0);
  });

  test('remembers for a bounded time', () {
    var now = DateTime(2026, 12, 4, 12);
    final repeats = SecureRepeats(now: () => now);
    final ds = DataSecure(groupKeys: keys.dataSecure!.groupKeys, sequenceNumbers: const {0x4009: 0});
    final (result, plain) = ds.receive(cemi);
    expect(result, SecureResult.decrypted);
    repeats.accepted(cemi, plain);
    expect(repeats.known(repetition), plain.sublist(0, 2) + [repetition[2]] + plain.sublist(3));
    expect(repeats.known(cemi), isNull, reason: 'not repeated');
    now = now.add(SecureRepeats.maxAge + const Duration(seconds: 1));
    expect(repeats.known(repetition), isNull);
  });
  test('our own frame: confirmation and repetition pass, a first sighting once per tap point', () {
    final repeats = SecureRepeats();
    final ds = DataSecure(groupKeys: keys.dataSecure!.groupKeys, sequenceNumbers: const {0x4009: 0});
    final (_, plain) = ds.receive(cemi);
    // As if we had sent [cemi] ourselves.
    repeats.sent(cemi, plain);
    final con = Uint8List.fromList(cemi)..[0] = 0x2E;
    expect(repeats.known(con), isNotNull);
    expect(repeats.known(con), isNotNull, reason: 'a confirmation never comes from the bus');
    expect(repeats.known(cemi, tap: 1), isNotNull, reason: 'copy at a further tap point');
    expect(repeats.known(cemi, tap: 2), isNotNull, reason: 'and at another one');
    expect(repeats.known(cemi, tap: 1), isNull, reason: 'the same tap point again: a replay');
    expect(repeats.known(repetition, tap: 1), isNotNull, reason: 'a repetition on the bus');
  });
}
