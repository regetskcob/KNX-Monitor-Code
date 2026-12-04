import 'dart:async';

import 'package:flutter/foundation.dart';

import '../l10n/locale_controller.dart';
import 'knx_tunnel.dart';

import 'package:knx/secure.dart';

/// Tunnel over KNX IP Secure (TCP, encrypted, AN159).
///
/// User ID and password are in the ETS at the interface's tunnel (or in the keyring); the device
/// authentication code is optional and verifies that it really is our own interface responding.
class SecureTunnel extends KnxTunnel {
  SecureTunnel(
    super.host, {
    super.port,
    super.requestedAddress,
    required this.userId,
    required this.userPassword,
    this.deviceAuthentication,
  }) : super(tcp: true);

  final int userId;
  final String userPassword;
  final String? deviceAuthentication;

  IpSecureSession? _session;
  Timer? _keepalive;

  /// Completes when [closeSession] ends a session that is still being set up.
  Completer<void>? _aborted;

  /// One session prepared in the background for the credentials that worked last, so an
  /// automatic reconnect does not wait for the key derivation. Each session is used only once
  /// (fresh key pair, fresh counters).
  static ({(int, String, String?) credentials, Future<IpSecureSession> session})? _spare;

  /// A new session for the credentials. The key derivation (PBKDF2, 65,536 rounds, twice with a
  /// device code) takes up to seconds on slow devices, so it runs in a background isolate.
  @visibleForTesting
  static Future<IpSecureSession> newSession(int userId, String userPassword, String? deviceAuthentication) {
    final credentials = (userId, userPassword, deviceAuthentication);
    final spare = _spare;
    if (spare != null && spare.credentials == credentials) {
      _spare = null;
      // A failed preparation (isolate error) only means this connect derives the keys itself.
      return spare.session.catchError((Object _) => compute(_createSession, credentials));
    }
    return compute(_createSession, credentials);
  }

  /// Prepares the next session for [credentials] (after a successful handshake).
  static void _prepare((int, String, String?) credentials) {
    if (_spare?.credentials == credentials) return;
    final session = compute(_createSession, credentials);
    // A failed preparation only means the next connect derives the keys itself.
    session.ignore();
    _spare = (credentials: credentials, session: session);
  }

  /// Whether a session is prepared.
  @visibleForTesting
  static bool get prepared => _spare != null;

  /// Forgets the prepared session and with it the keys derived from the password (keyring
  /// replaced or removed, credentials changed, tests).
  static void forgetSpare() => _spare = null;

  /// Puts [session] in place as the prepared session for the credentials (tests).
  @visibleForTesting
  static void debugPrepare(
    int userId,
    String userPassword,
    String? deviceAuthentication,
    Future<IpSecureSession> session,
  ) {
    session.ignore();
    _spare = (credentials: (userId, userPassword, deviceAuthentication), session: session);
  }

  @override
  String get kind => 'IP Secure';

  @override
  bool get supportsBusMonitor => false;

  @override
  @protected
  Future<void> openSession() async {
    final aborted = _aborted = Completer<void>();
    // Disconnected or lost while waiting: end at once instead of at the handshake's timeout.
    final abort = aborted.future.then<Never>((_) => throw const IpSecureException('closed'));
    final IpSecureSession session;
    try {
      session = await Future.any([newSession(userId, userPassword, deviceAuthentication), abort]);
      _session = session;
      session.onStatus = (status) {
        if (status != IpSecureSession.statusKeepalive && status != IpSecureSession.statusOk) {
          connectionLost(s.secureSessionClosed);
        }
      };
      await Future.any([session.handshake(sendRaw), abort]);
      _prepare((userId, userPassword, deviceAuthentication));
    } on IpSecureException catch (e) {
      throw switch (e.reason) {
        'auth' => KnxException(s.secureAuthFailed, ConnectProblem.secureAuth),
        'device' => KnxException(s.secureDeviceAuthFailed, ConnectProblem.secureDevice),
        _ => KnxException(s.errorGatewayNoResponse, ConnectProblem.noResponse),
      };
    }
    // Without traffic the gateway closes the session after 60 s.
    _keepalive = Timer.periodic(const Duration(seconds: 50), (_) {
      if (session.established) sendRaw(session.keepalive());
    });
  }

  @override
  @protected
  List<int> encodeOutgoing(List<int> frame) => _session?.established == true ? _session!.wrap(frame) : frame;

  @override
  @protected
  Uint8List? decodeIncoming(Uint8List packet) => _session?.handle(packet);

  @override
  @protected
  void closeSession() {
    final aborted = _aborted;
    _aborted = null;
    if (aborted != null && !aborted.isCompleted) aborted.complete();
    _keepalive?.cancel();
    _keepalive = null;
    final session = _session;
    _session = null;
    if (session != null && session.established) sendRaw(session.close());
  }
}

IpSecureSession _createSession((int, String, String?) c) =>
    IpSecureSession(userId: c.$1, userPassword: c.$2, deviceAuthentication: c.$3);
