import 'dart:typed_data';

/// KNX Data Secure: copies of secured telegrams that are not attacks.
///
/// The replay check of [DataSecure.receive] accepts a sequence number once. Two kinds of frame
/// legitimately carry a sequence number again and would otherwise count as "MAC or sequence
/// number invalid":
///
/// - a repetition on the bus (repeat flag set, bit 5 of control field 1 cleared) of a telegram
///   that was already accepted: a receiver did not acknowledge and the sender sent it again;
/// - our own telegrams, which we encrypted ourselves: the interface's L_Data.con, the routing
///   link's own confirmation and copies of our frame seen at further tap points. A confirmation
///   and a repetition pass; a plain L_Data.ind of our frame only once per tap point, since a
///   tap point sees each frame once. A second one there is a replay of our frame.
///
/// Both are recognised by identity: everything the MAC covers plus the MAC itself must be
/// byte-identical to a frame accepted (or sent) shortly before. Only the repeat flag and the hop
/// count may differ, which are not protected. Such a frame gets the plaintext of the original;
/// a repetition keeps its repeat flag, so it shows and counts as repeated like an unsecured one.
class SecureRepeats {
  SecureRepeats({DateTime Function()? now}) : _now = now ?? DateTime.now;

  /// How long a frame is remembered. Repetitions follow within milliseconds, confirmations
  /// within the send timeout (3 s).
  static const maxAge = Duration(seconds: 10);

  /// Frames remembered at most per kind; older ones leave first.
  static const maxEntries = 128;

  final DateTime Function() _now;
  final _accepted = <String, _Known>{};
  final _sent = <String, _Known>{};

  /// Identity of a secured frame (see [SecureTapCache]): without the repeat flag and the hop count.
  static String? _key(List<int> cemi) {
    if (cemi.length < 2) return null;
    final i = 2 + cemi[1];
    if (cemi.length < i + 8) return null;
    return [
      cemi[i + 1] & 0x8F,
      ...cemi.sublist(i + 2, i + 6),
      ...cemi.sublist(i + 7),
    ].map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  /// APDU (TPCI/APCI and data) of a plain cEMI frame, `null` if it is too short.
  static List<int>? _apduOf(List<int> plain) {
    if (plain.length < 2) return null;
    final j = 2 + plain[1];
    if (plain.length < j + 8) return null;
    final end = j + 8 + plain[j + 6];
    return end > plain.length ? null : plain.sublist(j + 7, end);
  }

  void _remember(Map<String, _Known> into, List<int> secured, List<int> plain) {
    final key = _key(secured);
    final apdu = _apduOf(plain);
    if (key == null || apdu == null) return;
    final now = _now();
    into.removeWhere((_, v) => now.difference(v.time) > maxAge);
    while (into.length >= maxEntries) {
      into.remove(into.keys.first);
    }
    into[key] = _Known(apdu, now);
  }

  /// Notes a received frame [secured] that [DataSecure.receive] accepted, with its decryption.
  void accepted(List<int> secured, List<int> plain) => _remember(_accepted, secured, plain);

  /// Notes our own frame [secured], encrypted from [plain] before sending.
  void sent(List<int> secured, List<int> plain) {
    if (!identical(secured, plain)) _remember(_sent, secured, plain);
  }

  /// The plaintext of [cemi] if it is a repetition of an accepted frame or one of our own frames,
  /// otherwise `null` (then it really is invalid). The result keeps message code and control
  /// field 1 of [cemi]. [tap]: the tap point [cemi] arrived at; our own frame as a first
  /// transmission (L_Data.ind without the repeat flag) counts once per tap point.
  Uint8List? known(Uint8List cemi, {int tap = 0}) {
    final key = _key(cemi);
    if (key == null) return null;
    final now = _now();
    bool fresh(_Known? k) => k != null && !now.difference(k.time).isNegative && now.difference(k.time) <= maxAge;
    final i = 2 + cemi[1];
    final own = _sent[key];
    final confirmation = cemi[0] == 0x2E;
    final repeated = cemi[0] == 0x29 && cemi[i] & 0x20 == 0;
    final firstSighting = cemi[0] == 0x29 && !repeated;
    final _Known? hit;
    if (fresh(own) && (confirmation || repeated || (firstSighting && own!.seenAt.add(tap)))) {
      hit = own;
    } else if (repeated && fresh(_accepted[key])) {
      hit = _accepted[key];
    } else {
      hit = null;
    }
    if (hit == null) return null;
    return Uint8List.fromList([...cemi.sublist(0, i + 6), hit.apdu.length - 1, ...hit.apdu]);
  }

  /// Forgets everything (keys changed).
  void clear() {
    _accepted.clear();
    _sent.clear();
  }
}

class _Known {
  _Known(this.apdu, this.time);
  final List<int> apdu;
  final DateTime time;

  /// Tap points where our own frame was seen as a first transmission (see [SecureRepeats.known]).
  final seenAt = <int>{};
}

/// Shared by all tunnels of the open monitor: a frame sent through one tap point comes back at
/// the others.
final secureRepeats = SecureRepeats();
