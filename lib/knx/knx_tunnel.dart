import 'dart:async';

import 'package:flutter/foundation.dart';

import '../l10n/locale_controller.dart';
import '../platform/tcp.dart';
import '../platform/udp.dart';
import 'busmon.dart';
import 'gateway_info.dart';
import 'network_error.dart';

import 'package:knx/secure.dart';

import 'secure/secure_repeats.dart';
import 'secure/secure_tap_cache.dart';
import 'secure/keyring_store.dart';
import '../model/tap_points.dart';
import 'telegram.dart';

enum TunnelState { disconnected, connecting, connected }

/// Reason for a connection error, for help with a next step.
enum ConnectProblem {
  /// No response to the connection request (wrong IP, other network, port).
  noResponse,

  /// Network unreachable (no Wi-Fi, invalid address, firewall).
  network,

  /// All tunnels in use (ETS, visualisation, logic module hold them).
  noFreeTunnel,

  /// Requested fixed tunnel address in use or rejected.
  tunnelAddress,

  /// The gateway does not support tunnelling or this tunnel type.
  unsupported,

  /// IP Secure: user or password rejected.
  secureAuth,

  /// IP Secure: device authentication code does not match.
  secureDevice,

  /// IP Secure selected, but no credentials stored.
  secureMissing,

  /// Routing (multicast) not possible.
  routing,
}

/// [ConnectProblem] for its name (from the add-on server), otherwise `null`.
ConnectProblem? connectProblemNamed(String? name) => name == null ? null : ConnectProblem.values.asNameMap()[name];

class KnxException implements Exception {
  const KnxException(this.message, [this.problem]);
  final String message;

  /// Known reason, otherwise `null`.
  final ConnectProblem? problem;
  @override
  String toString() => message;
}

/// Minimal KNXnet/IP tunnelling client (UDP or TCP, link layer).
///
/// Establishes a tunnel connection, acknowledges incoming tunnelling requests, keeps the connection
/// alive with a heartbeat, delivers group telegrams via [telegrams] and sends read/write telegrams.
///
/// Subclasses (routing, IP Secure, shared tunnel in the add-on, demo) override [connect],
/// [disconnect] and [transmit] and feed received frames in via [receiveCemi].
class KnxTunnel {
  KnxTunnel(
    this.host, {
    this.port = 3671,
    this.busMonitor = false,
    this.tcp = false,
    this.requestedAddress,
    this.fallback = true,
  }) {
    tapPoints.addListener(_followGaps);
  }

  final String host;
  final int port;

  /// Tunnel over TCP instead of UDP (KNXnet/IP 2.0) – more robust against packet loss.
  final bool tcp;

  /// Requested tunnel address (tunnelling v2, "Extended CRI").
  final int? requestedAddress;

  /// If [requestedAddress] is in use or unknown, take a free slot.
  final bool fallback;

  /// Short description of the connection type for display and diagnostics.
  String get kind => tcp ? 'TCP' : 'UDP';

  /// Whether a bus monitor tunnel can be opened over the same interface.
  bool get supportsBusMonitor => true;

  /// Bus monitor tunnel: all frames including acknowledgements and errors ([busmon]); sending is
  /// not possible.
  final bool busMonitor;

  final _busmon = StreamController<BusmonFrame>.broadcast();

  /// Raw frames in bus monitor mode.
  Stream<BusmonFrame> get busmon => _busmon.stream;

  final state = ValueNotifier(TunnelState.disconnected);

  /// Reason for the last disconnection, unless disconnected by us.
  final error = ValueNotifier<String?>(null);

  /// Device name of the gateway (from DESCRIPTION_RESPONSE), once known.
  final deviceName = ValueNotifier<String?>(null);

  /// Full self-description of the gateway, once known.
  final gatewayInfo = ValueNotifier<GatewayInfo?>(null);

  /// Communication channel of the tunnel connection (for the gateway info).
  int get channel => _channel;

  /// Individual address the gateway assigned to this tunnel.
  int? tunnelAddress;

  final _telegrams = StreamController<Telegram>.broadcast();
  Stream<Telegram> get telegrams => _telegrams.stream;

  /// Tap points behind this connection (issue #8): MultiTunnel in the app, or the server's tap
  /// points for a SharedTunnel. Empty with a single one.
  final tapPoints = ValueNotifier<List<TapStatus>>(const []);

  /// Number of this connection among the tap points of a MultiTunnel (0 = first, or alone).
  int tapIndex = 0;

  TapMerger? _tapMerger;
  final _tapBacklog = TapBacklog();
  Timer? _tapFlush;
  int _tapOfFrame = 0;

  /// All data frames including individual addressing (for device diagnostics).
  final _frames = StreamController<CemiFrame>.broadcast();
  Stream<CemiFrame> get frames => _frames.stream;

  UdpEndpoint? _socket;
  StreamSubscription<Datagram>? _socketSub;
  TcpStream? _tcp;
  StreamSubscription<Uint8List>? _tcpSub;
  String? _gateway;

  /// Local address for the HPAI; `null` = NAT mode.
  List<int>? _localIp;
  int _channel = 0;
  int? _lastSeq;
  int _sendSeq = 0;
  Timer? _heartbeat;
  Timer? _heartbeatTimeout;
  Completer<Uint8List>? _connectResponse;
  Completer<int>? _ack;
  int? _ackSeq;
  Future<void> _sendQueue = Future.value();

  static const _descriptionRequest = 0x0203;
  static const _descriptionResponse = 0x0204;
  static const _connectRequest = 0x0205;
  static const _connectResponseType = 0x0206;
  static const _stateRequest = 0x0207;
  static const _stateResponse = 0x0208;
  static const _disconnectRequest = 0x0209;
  static const _disconnectResponse = 0x020A;
  static const _tunnelRequest = 0x0420;
  static const _tunnelAck = 0x0421;

  /// Counts connection attempts; [_cleanup] ends the running one. A [connect]
  /// that comes back from an `await` and finds another number was disconnected
  /// or disposed in the meantime and must neither go on nor tear down what a
  /// later attempt has built.
  int _attempt = 0;
  bool _disposed = false;

  /// The attempt the connection was lost during ([_lost] while connecting), with its reason. Unlike
  /// an attempt ended by [disconnect] or [dispose], [connect] must fail for it.
  int? _lostAttempt;
  ConnectProblem? _lostProblem;

  Future<void> connect({Duration timeout = const Duration(seconds: 5)}) async {
    if (_disposed || state.value != TunnelState.disconnected) return;
    state.value = TunnelState.connecting;
    error.value = null;
    final attempt = ++_attempt;
    // Ended in the meantime: quietly when disconnected or disposed, with the reason when lost.
    bool stale() {
      if (attempt == _attempt) return false;
      if (_lostAttempt == attempt) throw KnxException(error.value ?? s.errorNotConnected, _lostProblem);
      return true;
    }

    try {
      final gateway = await resolveIPv4(host);
      if (stale()) return;
      _gateway = formatIPv4(gateway);
      if (tcp) {
        final stream = await TcpStream.open(_gateway!, port);
        if (stale()) return stream.close();
        _tcp = stream;
        _tcpSub = stream.packets.listen((p) {
          final plain = decodeIncoming(p);
          if (plain != null) _onPacket(plain);
        }, onError: (Object e) => _lost(networkErrorText('$e'), ConnectProblem.network));
        await openSession();
        if (stale()) return;
      } else {
        final local = await localAddressFor(gateway);
        if (stale()) return;
        final socket = await UdpEndpoint.open();
        if (stale()) return socket.close();
        _localIp = local;
        _socket = socket;
        _socketSub = socket.datagrams.listen(
          _onDatagram,
          onError: (Object e) => _lost(networkErrorText('$e'), ConnectProblem.network),
        );
      }

      var res = await _requestConnection(requestedAddress, timeout);
      if (stale()) return;
      if (res[7] != 0 && requestedAddress != null && fallback && _addressProblem(res[7])) {
        res = await _requestConnection(null, timeout);
        if (stale()) return;
      }
      final status = res[7];
      if (status != 0) throw KnxException(_statusText(status), _statusProblem(status));
      _channel = res[6];
      tunnelAddress = res.length >= 20 ? (res[18] << 8) | res[19] : null;
      _lastSeq = null;
      _sendSeq = 0;
      state.value = TunnelState.connected;
      _heartbeat = Timer.periodic(heartbeatInterval, (_) => _sendHeartbeat());
      if (gatewayInfo.value == null && !tcp) _send(_descriptionRequest, _hpai());
    } on UdpException catch (e) {
      if (stale()) return;
      _cleanup();
      throw KnxException(networkErrorText(e.message), ConnectProblem.network);
    } catch (_) {
      // An attempt that was given up fails late (timeout): not its business.
      if (stale()) return;
      _cleanup();
      rethrow;
    }
  }

  Future<Uint8List> _requestConnection(int? address, Duration timeout) {
    _connectResponse = Completer();
    _send(_connectRequest, [
      ..._hpai(),
      ..._hpai(),
      // CRI: tunnel, bus monitor or link layer; with an address as Extended CRI
      if (address == null || busMonitor) ...[
        0x04,
        0x04,
        busMonitor ? 0x80 : 0x02,
        0x00,
      ] else ...[
        0x06,
        0x04,
        0x02,
        0x00,
        address >> 8,
        address & 0xFF,
      ],
    ]);
    return _connectResponse!.future.timeout(
      timeout,
      onTimeout: () => throw KnxException(s.errorGatewayNoResponse, ConnectProblem.noResponse),
    );
  }

  /// Reasons for which a tunnel without a fixed address may still work.
  static bool _addressProblem(int status) => const {0x23, 0x25, 0x28, 0x2D, 0x2E}.contains(status);

  Future<void> disconnect() async {
    if (state.value == TunnelState.connected) {
      _send(_disconnectRequest, [_channel, 0x00, ..._hpai()]);
      // Wait briefly so the packet goes out before the socket closes.
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    _cleanup();
  }

  void dispose() {
    _disposed = true;
    // disconnect() waits briefly; datagrams from that time must no longer flow into the streams
    // that are about to close.
    _socketSub?.cancel();
    _socketSub = null;
    disconnect();
    _tapFlush?.cancel();
    if (tapPoints.value.isNotEmpty) {
      if (tapLabels.value.isNotEmpty) tapLabels.value = const [];
      tapGaps.update(const [], DateTime.now());
      secureTapCache.clear();
    }
    tapPoints.removeListener(_followGaps);
    _telegrams.close();
    _frames.close();
    _busmon.close();
  }

  /// Injects a telegram as if it came from the bus (tests, benchmark, screenshots).
  void inject(Telegram t) => _telegrams.add(t);

  /// For subclasses (IP Secure): after opening the TCP connection, before the tunnel request – e.g.
  /// to negotiate a session.
  @protected
  Future<void> openSession() async {}

  /// For subclasses (IP Secure): wraps an outgoing KNXnet/IP frame.
  @protected
  List<int> encodeOutgoing(List<int> frame) => frame;

  /// For subclasses (IP Secure): unwraps a received frame; `null` = discard.
  @protected
  Uint8List? decodeIncoming(Uint8List packet) => packet;

  /// For subclasses (IP Secure): ends the session before the connection closes.
  @protected
  void closeSession() {}

  /// For subclasses: sends raw bytes without [encodeOutgoing] (handshake).
  @protected
  void sendRaw(List<int> frame) => _tcp?.send(frame);

  /// For subclasses: a received cEMI frame (L_Data.ind/.con, bus monitor).
  @protected
  void receiveCemi(Uint8List input) {
    if (_telegrams.isClosed) return;
    var cemi = input;
    var viaTaps = false;
    var secured = false;
    // KNX Data Secure: decrypt with a loaded keyring, otherwise count.
    if (DataSecure.isSecure(cemi)) {
      final keys = KeyringStore.instance;
      final ds = keys.dataSecure;
      if (ds == null) {
        keys.withoutKey.value++;
      } else {
        // Several tap points: the identical frame from another tap point within the merge window
        // is a further sighting; everything else meets the replay check (SecureTapCache).
        final several = tapLabels.value.length > 1;
        final tap = _tapOfFrame != 0 ? _tapOfFrame : tapIndex;
        final (result, plain) = several ? secureTapCache.receive(ds, tap, cemi) : ds.receive(cemi);
        viaTaps = several;
        switch (result) {
          case SecureResult.decrypted:
            secureRepeats.accepted(cemi, plain);
            cemi = plain;
            secured = true;
          case SecureResult.noKey:
            keys.withoutKey.value++;
          case SecureResult.invalid:
            // A repetition of an accepted telegram or our own frame (confirmation, copy at another
            // tap point) is no attack: it carries a sequence number already used on purpose.
            final known = secureRepeats.known(cemi, tap: tap);
            if (known != null) {
              cemi = known;
              secured = true;
            } else if (cemi[0] != 0x2E) {
              // L_Data.con is always the confirmation of our own request, never a bus frame.
              keys.rejected.value++;
            }
          case SecureResult.plain:
            break;
        }
      }
    }
    if (cemi.isNotEmpty && cemi[0] == 0x2B) {
      final raw = BusmonFrame.parse(cemi);
      if (raw != null) _busmon.add(raw);
      return;
    }
    final frame = CemiFrame.parse(cemi);
    if (frame != null) _frames.add(frame);
    final t = Telegram.fromCemi(cemi);
    // For the emergency lighting log (`sec`): the mark travels with the frame (issue #6).
    if (secured && t != null) markDataSecure(t);
    // So the cache recognises it when the merger gives it back (first copy or further sighting).
    if (viaTaps) secureTapCache.tag(t?.raw ?? const []);
    if (t != null) _deliver(_tapOfFrame, t);
  }

  /// A received cEMI frame from tap point [tap] (issue #8); see [useTaps].
  @protected
  void receiveCemiAt(int tap, Uint8List cemi) {
    _tapOfFrame = tap;
    try {
      receiveCemi(cemi);
    } finally {
      _tapOfFrame = 0;
    }
  }

  /// Merges telegrams of [live] tap points ([receiveCemiAt]) into one stream; [live] ≤ 1 and no
  /// windows ends merging once nothing is pending. [hand] are the windows set by hand among
  /// [windows]: only those count for Data Secure, not the measured ones.
  @protected
  void useTaps(int live, {Map<int, Duration> windows = const {}, Map<int, Duration> hand = const {}}) {
    final m = _tapMerger ??= TapMerger();
    m.taps = live < 1 ? 1 : live;
    m.windows
      ..clear()
      ..addAll(windows);
    secureTapCache.windows = Map.of(hand);
  }

  void _deliver(int tap, Telegram t) {
    final m = _tapMerger;
    if (m == null) {
      _telegrams.add(tap == 0 ? t : t.atTap(tap));
      return;
    }
    final ready = m.add(tap, t);
    _emitMerged(ready);
    // Never hold back without limit (clock set back, flood).
    if (_tapBacklog.note(fed: 1, left: TapBacklog.leaving(ready), pending: m.pending)) _emitMerged(m.flushAll());
    _scheduleTapFlush();
  }

  void _emitMerged(List<Telegram> ready) {
    if (_telegrams.isClosed) return;
    for (final t in ready) {
      // A Data Secure copy that did not end up in the entry of its first copy is a replay.
      if (!secureTapCache.released(t.raw, merged: t.sightings.isNotEmpty)) {
        KeyringStore.instance.rejected.value++;
        continue;
      }
      _telegrams.add(t);
    }
  }

  void _scheduleTapFlush() {
    _tapFlush?.cancel();
    final due = _tapMerger?.nextDue;
    if (due == null) return;
    var wait = due.difference(DateTime.now());
    if (wait.isNegative) wait = Duration.zero;
    _tapFlush = Timer(wait, () {
      final ready = _tapMerger?.flush(DateTime.now()) ?? const <Telegram>[];
      _tapBacklog.note(left: TapBacklog.leaving(ready), pending: _tapMerger?.pending ?? false);
      _emitMerged(ready);
      _scheduleTapFlush();
    });
  }

  /// Keeps [tapGaps] in step with [tapPoints]: when which tap point was away.
  void _followGaps() => tapGaps.update(tapPoints.value, tapNow);

  /// The time the tap points' gaps are noted with; the demo house has its own clock.
  @protected
  DateTime get tapNow => DateTime.now();

  /// For subclasses: the connection was lost.
  @protected
  void connectionLost(String reason) => _lost(reason);

  /// Hands an L_Data.req to the interface. Returns once it has accepted it; otherwise throws
  /// [KnxException].
  @protected
  Future<void> transmit(Uint8List cemi) => _sendTunnel(cemi);

  /// Check before every send. Set only with the team feature (`Team`); otherwise `null` and without
  /// any effect. Throws [KnxException] if the role does not allow it, and writes the send log.
  /// Lives here so that all write paths (send, planner, replay) pass through it.
  static Future<void> Function(int destination, {required bool read, int? small, List<int> data})? sendGate;

  /// Sends GroupValueRead to [destination]. Result as with [sendFrame]: confirmation by the bus.
  Future<bool?> read(int destination) {
    final gate = sendGate;
    if (gate == null) return sendFrame(buildGroupRequest(destination, TelegramType.read));
    return gate(destination, read: true).then((_) => sendFrame(buildGroupRequest(destination, TelegramType.read)));
  }

  /// Sends GroupValueWrite. Either [small] (0–63, e.g. DPT 1) or [data].
  Future<bool?> write(int destination, {int? small, List<int> data = const []}) {
    final gate = sendGate;
    if (gate == null) return sendFrame(buildGroupRequest(destination, TelegramType.write, small: small, data: data));
    return gate(
      destination,
      read: false,
      small: small,
      data: data,
    ).then((_) => sendFrame(buildGroupRequest(destination, TelegramType.write, small: small, data: data)));
  }

  /// Sends an L_Data.req and waits for the confirmation (L_Data.con).
  ///
  /// `true` = acknowledged by the bus, `false` = not acknowledged (e.g. no receiver), `null` = no
  /// confirmation within [timeout]. Throws [KnxException] if the gateway does not accept the frame.
  Future<bool?> sendFrame(Uint8List cemi, {Duration timeout = const Duration(seconds: 3)}) {
    final i = 2 + cemi[1]; // after message code and additional info
    final group = cemi[i + 1] & 0x80 != 0;
    final destination = (cemi[i + 4] << 8) | cemi[i + 5];
    // One frame at a time until its confirmation (or the timeout): the
    // confirmation carries no reference to the request, so two frames to the
    // same destination in flight could not be told apart.
    final f = _sendQueue.then((_) async {
      final confirmation = Completer<bool?>();
      final secured = _secured(cemi);
      final sub = frames.listen((f) {
        if (f.isConfirmation &&
            f.destination == destination &&
            f.groupAddressed == group &&
            (!sharedConfirmations || _sameTpdu(f.tpdu, cemi) || _sameTpdu(f.tpdu, secured)) &&
            !confirmation.isCompleted) {
          confirmation.complete(!f.confirmError);
        }
      });
      try {
        await transmit(secured);
        return await confirmation.future.timeout(timeout, onTimeout: () => null);
      } finally {
        await sub.cancel();
      }
    });
    _sendQueue = f.then((_) {}, onError: (_) {});
    return f;
  }

  /// Whether confirmations of other senders arrive here too (the add-on server hands every view
  /// the confirmations of all views). Then a confirmation must also carry the same TPDU as the
  /// frame sent; one with another value to the same destination belongs to someone else.
  @protected
  bool get sharedConfirmations => false;

  /// Whether [tpdu] (from a confirmation) is the TPDU of the request [cemi].
  static bool _sameTpdu(List<int> tpdu, Uint8List cemi) {
    final i = 2 + cemi[1];
    if (cemi.length < i + 8) return false;
    final sent = cemi.sublist(i + 7, (i + 8 + cemi[i + 6]).clamp(i + 8, cemi.length));
    return listEquals(sent, tpdu);
  }

  // ---------------------------------------------------------------------------

  /// Secured group address: encrypt (the source goes into the MAC).
  Uint8List _secured(Uint8List plain) {
    final ds = KeyringStore.instance.dataSecure;
    if (ds == null || tunnelAddress == null) return plain;
    final secured = ds.send(plain, source: tunnelAddress!);
    secureRepeats.sent(secured, plain);
    return secured;
  }

  Future<void> _sendTunnel(Uint8List cemi) async {
    if (state.value != TunnelState.connected) {
      throw KnxException(s.errorNotConnected);
    }
    final seq = _sendSeq;
    if (tcp) {
      // TCP: no tunnel acknowledgement, TCP ensures delivery.
      _send(_tunnelRequest, [0x04, _channel, seq, 0x00, ...cemi]);
      _sendSeq = (seq + 1) & 0xFF;
      return;
    }
    for (var attempt = 0; attempt < 2; attempt++) {
      _ack = Completer();
      _ackSeq = seq;
      _send(_tunnelRequest, [0x04, _channel, seq, 0x00, ...cemi]);
      try {
        final status = await _ack!.future.timeout(const Duration(seconds: 1));
        _sendSeq = (seq + 1) & 0xFF;
        if (status != 0) {
          throw KnxException(s.errorTelegramRejected(status.toRadixString(16)));
        }
        return;
      } on TimeoutException {
        // repeat once
      } finally {
        _ack = null;
      }
    }
    // No acknowledgement twice: the connection counts as lost (KNXnet/IP
    // tunnelling). Staying on it with the same sequence number would make the
    // gateway drop the next, different frame as a repetition.
    _lost(s.errorNoAck);
    throw KnxException(s.errorNoAck);
  }

  void _onDatagram(Datagram dg) {
    // Only our own gateway: otherwise anyone on the LAN with a guessed channel ID could disconnect
    // the tunnel or inject telegrams.
    if (dg.host != _gateway) return;
    _onPacket(dg.data);
  }

  void _onPacket(Uint8List p) {
    if (p.length < 6 || p[0] != 0x06 || p[1] != 0x10) return;
    final service = (p[2] << 8) | p[3];

    switch (service) {
      case _connectResponseType:
        if (p.length >= 8 && !(_connectResponse?.isCompleted ?? true)) {
          _connectResponse!.complete(p);
        }
      case _tunnelRequest:
        _onTunnelRequest(p);
      case _tunnelAck:
        if (p.length >= 10 && p[7] == _channel && p[8] == _ackSeq) {
          if (!(_ack?.isCompleted ?? true)) _ack!.complete(p[9]);
        }
      case _stateResponse:
        if (p.length >= 8 && p[6] == _channel) {
          _heartbeatTimeout?.cancel();
          if (p[7] != 0) _lost(s.errorClosedByGateway);
        }
      case _disconnectRequest:
        if (p.length >= 7 && p[6] == _channel) {
          _send(_disconnectResponse, [_channel, 0x00]);
          _lost(s.errorClosedByGateway);
        }
      case _descriptionResponse:
        final info = GatewayInfo.parse(Uint8List.sublistView(p, 6));
        if (info != null) {
          gatewayInfo.value = info;
          if (info.name.isNotEmpty) deviceName.value = info.name;
        }
    }
  }

  void _onTunnelRequest(Uint8List p) {
    // The connection header length comes from the packet: it must not point past its end.
    if (p.length < 10 || p[7] != _channel || 6 + p[6] > p.length) return;
    if (!tcp) {
      final seq = p[8];
      _send(_tunnelAck, [0x04, _channel, seq, 0x00]);
      if (seq == _lastSeq) return; // repetition
      _lastSeq = seq;
    }
    receiveCemi(Uint8List.sublistView(p, 6 + p[6]));
  }

  /// Interval of the connection state request (KNXnet/IP: 60 s).
  @visibleForTesting
  static Duration heartbeatInterval = const Duration(seconds: 60);

  /// Wait for the connection state response before asking again (KNXnet/IP: 10 s, three times).
  @visibleForTesting
  static Duration heartbeatTimeout = const Duration(seconds: 10);

  void _sendHeartbeat([int attempt = 1]) {
    if (state.value != TunnelState.connected) return;
    _send(_stateRequest, [_channel, 0x00, ..._hpai()]);
    _heartbeatTimeout?.cancel();
    _heartbeatTimeout = Timer(heartbeatTimeout, () {
      if (attempt >= 3) {
        _lost(s.errorGatewayStoppedResponding);
      } else {
        _sendHeartbeat(attempt + 1);
      }
    });
  }

  void _lost(String reason, [ConnectProblem? problem]) {
    if (state.value == TunnelState.disconnected) return;
    if (state.value == TunnelState.connecting) {
      _lostAttempt = _attempt;
      _lostProblem = problem;
    }
    error.value = reason;
    _cleanup();
  }

  void _cleanup() {
    _attempt++;
    closeSession();
    _heartbeat?.cancel();
    _heartbeatTimeout?.cancel();
    _socketSub?.cancel();
    _socketSub = null;
    final socket = _socket;
    final pending = _connectResponse;
    _connectResponse = null;
    if (pending != null && !pending.isCompleted) {
      // The attempt waiting for it ends now instead of at its timeout.
      pending.completeError(const _Abandoned());
      if (socket != null && _gateway != null) _closeLate(socket, _gateway!, _hpai());
    } else {
      socket?.close();
    }
    _socket = null;
    _tcpSub?.cancel();
    _tcpSub = null;
    _tcp?.close();
    _tcp = null;
    state.value = TunnelState.disconnected;
  }

  /// A CONNECT_REQUEST is out, but the attempt was given up (UDP). The gateway may still accept it
  /// and would then keep a tunnel slot for a client that never comes (until its own timeout of
  /// 120 s). So keep the socket a little longer and end a late connection at once.
  void _closeLate(UdpEndpoint socket, String gateway, List<int> hpai) {
    StreamSubscription<Datagram>? sub;
    void close() {
      unawaited(sub?.cancel());
      socket.close();
    }

    final timer = Timer(const Duration(seconds: 5), close);
    sub = socket.datagrams.listen((dg) {
      final p = dg.data;
      if (dg.host != gateway || p.length < 8 || p[0] != 0x06 || p[1] != 0x10) return;
      if (((p[2] << 8) | p[3]) != _connectResponseType) return;
      timer.cancel();
      if (p[7] == 0) {
        const len = 6 + 2 + 8;
        socket.send([0x06, 0x10, 0x02, 0x09, 0x00, len, p[6], 0x00, ...hpai], gateway, port);
      }
      // Let the packet leave before the socket closes.
      Timer(const Duration(milliseconds: 50), close);
    }, onError: (Object _) {});
  }

  void _send(int service, List<int> body) {
    final len = 6 + body.length;
    final frame = [0x06, 0x10, service >> 8, service & 0xFF, len >> 8, len & 0xFF, ...body];
    if (_tcp != null) {
      _tcp!.send(encodeOutgoing(frame));
    } else {
      _socket?.send(frame, _gateway!, port);
    }
  }

  /// Host Protocol Address Information (UDP or TCP, IPv4).
  List<int> _hpai() {
    if (tcp) return [0x08, 0x02, 0, 0, 0, 0, 0, 0];
    final p = _socket?.port ?? 0;
    final ip = _localIp;
    // 0.0.0.0:0 = NAT mode: the gateway responds to the sender address.
    if (ip == null || p == 0) return [0x08, 0x01, 0, 0, 0, 0, 0, 0];
    return [0x08, 0x01, ...ip, p >> 8, p & 0xFF];
  }

  /// Status codes according to KNXnet/IP Core (03.08.02).
  static ConnectProblem? _statusProblem(int status) => switch (status) {
    0x24 => ConnectProblem.noFreeTunnel,
    0x25 || 0x2E || 0x28 || 0x2D => ConnectProblem.tunnelAddress,
    0x22 || 0x23 || 0x29 => ConnectProblem.unsupported,
    _ => null,
  };

  static String _statusText(int status) => switch (status) {
    0x22 => s.errorTunnelUnsupported,
    0x23 => s.errorOptionUnsupported,
    0x24 => s.errorNoFreeTunnel,
    0x25 || 0x2E => s.errorTunnelAddressInUse,
    0x28 || 0x2D => s.errorTunnelAddressRejected,
    0x29 => s.errorLayerUnsupported,
    _ => s.errorConnectionRejected(status.toRadixString(16)),
  };
}

/// Ends a connection attempt that was given up while it waited for the gateway.
class _Abandoned implements Exception {
  const _Abandoned();
}
