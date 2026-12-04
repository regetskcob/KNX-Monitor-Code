import 'package:flutter_test/flutter_test.dart';
import 'package:knx_monitor/knx/knx_tunnel.dart';
import 'package:knx_monitor/knx/secure/keyring_store.dart';
import 'package:knx_monitor/knx/secure_tunnel.dart';
import 'package:knx_monitor/knx/telegram.dart';

import 'fake_tcp_gateway.dart';

/// The app's own tunnel over TCP and KNX IP Secure against a gateway on localhost.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TCP', () {
    late FakeTcpGateway gateway;
    setUp(() async => gateway = await FakeTcpGateway.start());
    tearDown(() => gateway.close());

    test('connects, receives, sends without tunnel acknowledgement and is confirmed', () async {
      final tunnel = KnxTunnel('127.0.0.1', port: gateway.port, tcp: true);
      addTearDown(tunnel.dispose);
      await tunnel.connect();
      expect(tunnel.state.value, TunnelState.connected);
      expect(tunnel.tunnelAddress, FakeTcpGateway.tunnelAddress);

      final got = <Telegram>[];
      final sub = tunnel.telegrams.listen(got.add);
      addTearDown(sub.cancel);
      gateway.indicate(0x1105, parseGroup('1/2/3')!, [0x00, 0x81]);
      await until(() => got.isNotEmpty);
      expect(got.single.source, 0x1105);

      expect(await tunnel.write(parseGroup('1/2/4')!, small: 1), isTrue);
      expect(gateway.requests, hasLength(1));
    });

    test('the gateway closes the connection: disconnected with a reason', () async {
      final tunnel = KnxTunnel('127.0.0.1', port: gateway.port, tcp: true);
      addTearDown(tunnel.dispose);
      await tunnel.connect();
      gateway.drop();
      await until(() => tunnel.state.value == TunnelState.disconnected);
      expect(tunnel.error.value, isNotNull);
    });

    test('lost while connecting: connect fails instead of returning as if connected', () async {
      gateway.closeOnConnect = true;
      final tunnel = KnxTunnel('127.0.0.1', port: gateway.port, tcp: true);
      addTearDown(tunnel.dispose);
      final started = DateTime.now();
      await expectLater(tunnel.connect(), throwsA(isA<KnxException>()));
      expect(tunnel.state.value, TunnelState.disconnected);
      expect(tunnel.error.value, isNotNull);
      // Ends with the loss, not after the five seconds of the connect timeout.
      expect(DateTime.now().difference(started), lessThan(const Duration(seconds: 4)));
    });

    test('disconnect frees the tunnel at the gateway', () async {
      final tunnel = KnxTunnel('127.0.0.1', port: gateway.port, tcp: true);
      addTearDown(tunnel.dispose);
      await tunnel.connect();
      await tunnel.disconnect();
      await until(() => gateway.services.contains(0x0209));
      expect(tunnel.state.value, TunnelState.disconnected);
      expect(tunnel.error.value, isNull);
    });
  });

  group('IP Secure', () {
    late FakeTcpGateway gateway;
    setUp(() async => gateway = await FakeTcpGateway.start(userId: 2, userPassword: 'user1'));
    tearDown(() async {
      SecureTunnel.forgetSpare();
      await gateway.close();
    });

    test('handshake, then everything encrypted in both directions', () async {
      final tunnel = SecureTunnel('127.0.0.1', port: gateway.port, userId: 2, userPassword: 'user1');
      addTearDown(tunnel.dispose);
      await tunnel.connect();
      expect(tunnel.state.value, TunnelState.connected);
      expect(gateway.services, contains(0x0205), reason: 'the connect request arrived inside the wrapper');

      final got = <Telegram>[];
      final sub = tunnel.telegrams.listen(got.add);
      addTearDown(sub.cancel);
      gateway.indicate(0x1105, parseGroup('1/2/3')!, [0x00, 0x81]);
      await until(() => got.isNotEmpty);
      expect(got.single.destination, parseGroup('1/2/3'));
      expect(await tunnel.write(parseGroup('1/2/4')!, small: 0), isTrue);
    });

    test('wrong password: the problem says so', () async {
      final tunnel = SecureTunnel('127.0.0.1', port: gateway.port, userId: 2, userPassword: 'wrong');
      addTearDown(tunnel.dispose);
      await expectLater(
        tunnel.connect(),
        throwsA(isA<KnxException>().having((e) => e.problem, 'problem', ConnectProblem.secureAuth)),
      );
      expect(tunnel.state.value, TunnelState.disconnected);
    });

    test('a reconnect uses a session prepared in the background', () async {
      final tunnel = SecureTunnel('127.0.0.1', port: gateway.port, userId: 2, userPassword: 'user1');
      addTearDown(tunnel.dispose);
      expect(SecureTunnel.prepared, isFalse);
      await tunnel.connect();
      expect(SecureTunnel.prepared, isTrue);
      await tunnel.disconnect();
      await tunnel.connect();
      expect(tunnel.state.value, TunnelState.connected);
      // Taken by the reconnect and prepared anew; never handed out twice.
      expect(SecureTunnel.prepared, isTrue);
      final a = await SecureTunnel.newSession(2, 'user1', null);
      expect(SecureTunnel.prepared, isFalse);
      expect(a.userId, 2);
      expect(a.established, isFalse);
    });

    test('a failed prepared session: the connect derives the keys itself', () async {
      SecureTunnel.debugPrepare(2, 'user1', null, Future.error(StateError('isolate died')));
      final tunnel = SecureTunnel('127.0.0.1', port: gateway.port, userId: 2, userPassword: 'user1');
      addTearDown(tunnel.dispose);
      await tunnel.connect();
      expect(tunnel.state.value, TunnelState.connected);
    });

    test('removing the keyring forgets the prepared session', () async {
      final tunnel = SecureTunnel('127.0.0.1', port: gateway.port, userId: 2, userPassword: 'user1');
      addTearDown(tunnel.dispose);
      await tunnel.connect();
      expect(SecureTunnel.prepared, isTrue);
      await KeyringStore.deleteForInstallation('none');
      expect(SecureTunnel.prepared, isFalse);
    });
  });
}
