import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:knx/secure.dart';
import 'package:knx_monitor/platform/tcp.dart';

/// Minimal KNXnet/IP gateway over TCP for tests, optionally with KNX IP Secure (AN159).
///
/// Accepts one tunnel connection, answers connection state requests, confirms L_Data.req with an
/// L_Data.con and can send indications. With [userPassword] every frame after the handshake travels
/// in a SECURE_WRAPPER, as with a real secure interface.
class FakeTcpGateway {
  FakeTcpGateway._(this._server, {this.userId = 2, this.userPassword}) {
    _server.listen(_accept);
  }

  static Future<FakeTcpGateway> start({int userId = 2, String? userPassword}) async => FakeTcpGateway._(
    await ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
    userId: userId,
    userPassword: userPassword,
  );

  final ServerSocket _server;
  int get port => _server.port;

  static const tunnelAddress = 0x1126; // 1.1.38
  static const channel = 0x07;

  final int userId;

  /// IP Secure: password of [userId]; `null` = plain TCP.
  final String? userPassword;

  /// Closes the connection as soon as the CONNECT_REQUEST arrives (lost while connecting).
  bool closeOnConnect = false;

  /// Received L_Data.req.
  final requests = <Uint8List>[];

  /// Plain KNXnet/IP services received (after unwrapping).
  final services = <int>[];

  Socket? _client;
  final _splitter = KnxFrameSplitter();
  int _seq = 0;

  // IP Secure session state.
  Uint8List? _key;
  final _sessionId = 0x0101;
  int _sendSeq = 0;
  static const _serial = [0x00, 0xFA, 0x12, 0x34, 0x56, 0x78];

  Future<void> close() async {
    _client?.destroy();
    await _server.close();
  }

  /// Ends the TCP connection from the gateway side.
  void drop() => _client?.destroy();

  void _accept(Socket socket) {
    _client = socket;
    // Writes after the client has gone fail here; that is not the test's concern.
    socket.done.ignore();
    socket.listen((chunk) {
      for (final f in _splitter.add(chunk)) {
        _handle(f);
      }
    }, onError: (Object _) {});
  }

  /// Sends an L_Data.ind from [source] to group address [destination].
  void indicate(int source, int destination, List<int> apdu) => _tunnel([
    0x29,
    0x00,
    0xBC,
    0xE0,
    source >> 8,
    source & 0xFF,
    destination >> 8,
    destination & 0xFF,
    apdu.length - 1,
    ...apdu,
  ]);

  void _tunnel(List<int> cemi) => _send(0x0420, [0x04, channel, _seq++ & 0xFF, 0x00, ...cemi]);

  void _send(int service, List<int> body) {
    final len = 6 + body.length;
    final frame = [0x06, 0x10, service >> 8, service & 0xFF, len >> 8, len & 0xFF, ...body];
    _client?.add(_key == null ? frame : _wrap(frame));
  }

  void _handle(Uint8List p) {
    final service = (p[2] << 8) | p[3];
    if (userPassword != null) {
      switch (service) {
        case 0x0951: // SESSION_REQUEST
          _sessionRequest(p);
          return;
        case 0x0950: // SECURE_WRAPPER
          final plain = _unwrap(p);
          if (plain == null) return;
          if (((plain[2] << 8) | plain[3]) == 0x0953) {
            _authenticate(plain);
          } else {
            _plain(plain);
          }
          return;
        default:
          return; // nothing unencrypted after the handshake
      }
    }
    _plain(p);
  }

  void _plain(Uint8List p) {
    final service = (p[2] << 8) | p[3];
    services.add(service);
    switch (service) {
      case 0x0205: // CONNECT_REQUEST
        if (closeOnConnect) {
          _client?.destroy();
          return;
        }
        _send(0x0206, [
          channel,
          0x00,
          0x08,
          0x02,
          0,
          0,
          0,
          0,
          0,
          0,
          0x04,
          0x04,
          tunnelAddress >> 8,
          tunnelAddress & 0xFF,
        ]);
      case 0x0207: // CONNECTIONSTATE_REQUEST
        _send(0x0208, [channel, 0x00]);
      case 0x0209: // DISCONNECT_REQUEST
        _send(0x020A, [channel, 0x00]);
      case 0x0420: // TUNNELING_REQUEST: over TCP without acknowledgement
        final cemi = Uint8List.sublistView(p, 10);
        if (cemi[0] != 0x11) return;
        requests.add(Uint8List.fromList(cemi));
        _tunnel([0x2E, 0x00, cemi[2], cemi[3], tunnelAddress >> 8, tunnelAddress & 0xFF, ...cemi.sublist(6)]);
    }
  }

  // --- IP Secure, gateway side -------------------------------------------------------------

  Uint8List? _clientKey;
  Uint8List? _serverKey;

  void _sessionRequest(Uint8List p) {
    final clientKey = Uint8List.sublistView(p, 14, 46);
    final (private, public) = x25519KeyPair();
    _clientKey = Uint8List.fromList(clientKey);
    _serverKey = public;
    _key = null;
    final session = sha256(x25519(private, clientKey)).sublist(0, 16);
    // Without a device code the client does not check the MAC.
    final body = [_sessionId >> 8, _sessionId & 0xFF, ...public, ...List.filled(16, 0)];
    _client?.add([0x06, 0x10, 0x09, 0x52, 0x00, 6 + body.length, ...body]);
    _key = session;
  }

  void _authenticate(Uint8List plain) {
    final xor = [for (var i = 0; i < 32; i++) _clientKey![i] ^ _serverKey![i]];
    final userKey = deriveUserPassword(userPassword!);
    final expected = cbcMac(userKey, [0x06, 0x10, 0x09, 0x53, 0x00, 0x18, 0x00, plain[7], ...xor]);
    final counter0 = Uint8List(16)..[14] = 0xFF;
    final (_, mac) = ctr(userKey, counter0, plain.sublist(8, 24));
    final ok = plain[7] == userId && bytesEqual(expected, mac);
    _send(0x0954, [ok ? 0x00 : 0x01, 0x00]);
  }

  Uint8List _wrap(List<int> plain) {
    final key = _key!;
    final seq = _sendSeq++;
    final seqBytes = [for (var i = 5; i >= 0; i--) (seq >> (8 * i)) & 0xFF];
    const tag = [0x00, 0x00];
    final total = 38 + plain.length;
    final header = [0x06, 0x10, 0x09, 0x50, total >> 8, total & 0xFF];
    final mac = cbcMac(
      key,
      [...header, _sessionId >> 8, _sessionId & 0xFF],
      payload: plain,
      block0: [...seqBytes, ..._serial, ...tag, plain.length >> 8, plain.length & 0xFF],
    );
    final (data, macEnc) = ctr(key, [...seqBytes, ..._serial, ...tag, 0xFF, 0x00], mac, plain);
    return Uint8List.fromList([
      ...header,
      _sessionId >> 8,
      _sessionId & 0xFF,
      ...seqBytes,
      ..._serial,
      ...tag,
      ...data,
      ...macEnc,
    ]);
  }

  Uint8List? _unwrap(Uint8List p) {
    final key = _key;
    if (key == null) return null;
    final body = Uint8List.sublistView(p, 6);
    final counter = [...body.sublist(2, 16), 0xFF, 0x00];
    final (plain, macTr) = ctr(key, counter, body.sublist(body.length - 16), body.sublist(16, body.length - 16));
    final expected = cbcMac(
      key,
      [...p.sublist(0, 6), body[0], body[1]],
      payload: plain,
      block0: [...body.sublist(2, 16), plain.length >> 8, plain.length & 0xFF],
    );
    return bytesEqual(expected, macTr) ? plain : null;
  }
}

/// Waits until [condition] holds (polling), at most [timeout].
Future<void> until(bool Function() condition, {Duration timeout = const Duration(seconds: 5)}) async {
  final end = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(end)) throw TimeoutException('condition not met');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}
