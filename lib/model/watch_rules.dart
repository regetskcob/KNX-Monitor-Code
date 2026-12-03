import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../catalog_store.dart';
import '../knx/dali.dart';
import '../knx/telegram.dart';
import '../l10n/locale_controller.dart';
import '../platform/addon.dart';
import 'installation.dart';
import 'plan.dart';
import 'server_features.dart';
import 'telegram_log.dart';
import 'box_keyring_consent.dart';
import 'trigger.dart';

/// Watcher: alerts with a sound and notification as soon as a group address is
/// sent (optionally with a value). Same condition as the trigger recording
/// ([TriggerConfig]); the JSON format is designed so that the Busclear Box and the
/// add-on server can evaluate the same rules.
class WatchRule {
  const WatchRule({
    required this.id,
    required this.address,
    this.value,
    this.compare = ValueCompare.contains,
    this.sound = true,
    this.enabled = true,
    this.bits,
    this.title,
    this.known,
  });

  /// Watcher on new senders: fires once per individual address that is neither in the project
  /// (or the learned devices) nor in [known]. Stored on the broadcast group address 0/0/0 with a
  /// [value] no decoded value contains, like [WatchRule.flags]: an older app or server that does
  /// not know [known] then never fires instead of firing on every telegram.
  const WatchRule.newSenders({
    required this.id,
    required Set<int> this.known,
    required String this.title,
    this.sound = true,
    this.enabled = true,
  }) : address = 0,
       value = newSendersValue,
       compare = ValueCompare.contains,
       bits = null;

  /// [value] of a [WatchRule.newSenders] rule; never part of a decoded value.
  static const newSendersValue = 'senders';

  /// Watcher on the flags of a datapoint (see [bits]), e.g. "DALI fault" on a diagnostic address.
  /// [value] is set to a text no decoded value contains: an older app that does not know [bits]
  /// then never fires instead of firing on every telegram.
  const WatchRule.flags({
    required this.id,
    required this.address,
    required Map<String, Object?> this.bits,
    required String this.title,
    this.sound = true,
    this.enabled = true,
  }) : value = 'bits',
       compare = ValueCompare.contains,
       known = null;

  factory WatchRule.fromJson(Map<String, Object?> j) => tryParse(j) ?? (throw FormatException('watch rule: $j'));

  /// A rule from stored JSON; `null` for an entry that is no rule (wrong types, missing id or
  /// address). Every field is checked: the file may come from another device or an older app.
  static WatchRule? tryParse(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final address = json['address'];
    if (id is! String || id.isEmpty || address is! int || address < 0 || address > 0xFFFF) return null;
    final value = json['value'];
    final title = json['title'];
    final sound = json['sound'];
    final enabled = json['enabled'];
    return WatchRule(
      id: id,
      address: address,
      value: value is String ? value : null,
      compare: ValueCompare.values.asNameMap()[json['compare']] ?? ValueCompare.contains,
      sound: sound is bool ? sound : true,
      enabled: enabled is bool ? enabled : true,
      bits: switch (json['bits']) {
        final Map<Object?, Object?> m when m.keys.every((k) => k is String) => m.cast<String, Object?>(),
        _ => null,
      },
      title: title is String ? title : null,
      known: _knownOf(json['senders']),
    );
  }

  /// The known senders of a [WatchRule.newSenders] rule (`senders: {known: [...]}`); `null` for
  /// any other rule. Entries that are no individual address are dropped.
  static Set<int>? _knownOf(Object? senders) {
    if (senders is! Map) return null;
    final list = senders['known'];
    return {
      if (list is List)
        for (final a in list.take(0x10000))
          if (a is int && a >= 0 && a <= 0xFFFF) a,
    };
  }

  final String id;
  final int address;

  /// Optional: value to compare against (plain text, e.g. "Ein", on).
  final String? value;

  /// Comparison with [value]; older rules without one: "contains".
  final ValueCompare compare;

  /// With sound; otherwise only a notification and a notice in the app.
  final bool sound;
  final bool enabled;

  /// Check on the flags of the payload instead of a value ([bitsCheckMatches]): which flags, and
  /// optionally which DALI address. The add-on server checks the same form (check kind `bits`).
  final Map<String, Object?>? bits;

  /// Description of a [bits] rule ("DALI-Fehler · EVG 12"), in the language it was created in.
  final String? title;

  /// Senders the user marked as known (or learned as a baseline) for a [WatchRule.newSenders]
  /// rule; `null` for every other rule.
  final Set<int>? known;

  /// Whether this rule reports new senders instead of a group address.
  bool get watchesSenders => known != null;

  TriggerConfig get condition =>
      TriggerConfig(kind: TriggerKind.address, address: address, value: value, compare: compare);

  /// Whether [source] counts as a new sender for this rule: not in the project or the learned
  /// devices, not marked known, and none of [own] (our tunnel, the server's interfaces).
  bool isNewSender(int source, {Set<int> own = const {}}) =>
      known != null &&
      !known!.contains(source) &&
      !own.contains(source) &&
      CatalogStore.instance.device(source) == null;

  /// [own]: individual addresses of our own connection(s); only used by new-sender rules.
  bool matches(Telegram t, TelegramLog log, {Set<int> own = const {}}) {
    if (!enabled) return false;
    // Any telegram type counts, a read request from a foreign device too.
    if (watchesSenders) return !t.outgoing && isNewSender(t.source, own: own);
    final bits = this.bits;
    if (bits == null) return condition.matches(t, log);
    return t.destination == address && t.type != TelegramType.read && !t.isSmall && bitsCheckMatches(bits, t.data);
  }

  /// The stored [title] of a new-sender rule is for older apps; this one is in the current language.
  String describe() => watchesSenders ? s.usTitle : title ?? condition.describe();

  /// Datapoint types whose numeric value the server reads itself (like [numericValue]).
  static const _serverNumeric = {5, 6, 7, 8, 9, 12, 13, 14};

  /// The app does not send more matching raw values than this; the rule is then
  /// only checked by the app.
  static const _maxValues = 4096;

  static final _noLog = TelegramLog();

  /// For add-on and box: the rule in a form the server can check without its own
  /// DPT conversion – without a value every telegram, for numbers a comparison,
  /// otherwise the matching raw values (determined with the same check as in the
  /// app). `null` if that is not possible; then the app checks it.
  Map<String, Object?>? serverCheck() {
    // Flags: only a server that knows the check kind gets it; otherwise the app checks. The last
    // server's features count, so rules shared while disconnected keep their check on the box.
    final features = ServerFeatures.instance.lastServer;
    if (bits != null) return features.contains('bitsCheck') ? {'bits': bits} : null;
    // New senders: the server gets the whole known set (project devices included), since it has
    // no device list of its own; its own interfaces it knows itself.
    if (known case final known?) {
      if (!features.contains('sendersCheck')) return null;
      final all = {...known, ...CatalogStore.instance.catalog.devices.keys}.toList()..sort();
      return {
        'senders': {'known': all},
      };
    }
    final want = value?.trim() ?? '';
    if (want.isEmpty) return const {'any': true};
    final dpt = CatalogStore.instance.dptOf(address);
    final number = double.tryParse(want.replaceAll(',', '.'));
    if (compare != ValueCompare.contains && number != null && dpt != null && _serverNumeric.contains(dpt.main)) {
      return {
        'num': [dpt.main, dpt.sub],
        'op': compare.name,
        'n': number,
      };
    }
    final (small, bytes) = _shapeOf(dpt) ?? (false, -1);
    if (bytes < 0) return null;
    final values = <int>[];
    final count = small ? 64 : 1 << (8 * bytes);
    for (var v = 0; v < count; v++) {
      final t = Telegram(
        time: DateTime(2000),
        source: 0,
        destination: address,
        type: TelegramType.write,
        data: Uint8List.fromList(small ? [v] : [for (var i = bytes - 1; i >= 0; i--) (v >> (8 * i)) & 0xFF]),
        isSmall: small,
      );
      if (!condition.matches(t, _noLog)) continue;
      values.add(v);
      if (values.length > _maxValues) return null;
    }
    return {'small': small, 'bytes': bytes, 'values': values};
  }

  /// Payload of a datapoint type: in the APCI byte (≤ 6 bits) or number of bytes;
  /// `null` for types whose values cannot be enumerated.
  static (bool, int)? _shapeOf(Dpt? dpt) => switch (dpt?.main) {
    1 || 2 || 3 || 23 => (true, 0),
    4 || 5 || 6 || 17 || 18 || 20 || 26 => (false, 1),
    7 || 8 || 9 || 22 => (false, 2),
    _ => null,
  };

  WatchRule copyWith({bool? sound, bool? enabled, Set<int>? known}) => WatchRule(
    id: id,
    address: address,
    value: value,
    compare: compare,
    sound: sound ?? this.sound,
    enabled: enabled ?? this.enabled,
    bits: bits,
    title: title,
    known: known ?? this.known,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'address': address,
    if (value != null && value!.isNotEmpty) 'value': value,
    if (value != null && value!.isNotEmpty && compare != ValueCompare.contains) 'compare': compare.name,
    'sound': sound,
    'enabled': enabled,
    'bits': ?bits,
    'title': ?title,
    if (known case final known?) 'senders': {'known': known.toList()..sort()},
  };
}

/// Key under which a hit is debounced and throttled: per rule, for a new-sender rule per sender,
/// so a second new device within the cooldown is not swallowed.
String watchHitKey(WatchHit hit) => hit.rule.watchesSenders ? '${hit.rule.id}/${hit.telegram.source}' : hit.rule.id;

/// A hit: which rule, which telegram; [fromServer]: reported by the add-on or
/// box, the notification to Home Assistant has already been sent.
typedef WatchHit = ({WatchRule rule, Telegram telegram, bool fromServer});

/// The device's rules and their evaluation in the live monitor.
class WatchRules extends ValueNotifier<List<WatchRule>> {
  WatchRules._() : super(const []);

  static final instance = WatchRules._();
  static const _key = 'watch_rules';

  /// Rules for add-on and box, next to the installation's project.
  static const serverPath = 'watch_rules.json';

  /// Rules the server checks (ids); the app does not check them again on the
  /// shared tunnel.
  Set<String> _serverRules = const {};
  String? _shared;
  bool _following = false;
  bool _loaded = false;

  /// The same rule alerts at most this often (bouncing push buttons, cyclic
  /// senders) – otherwise it would ring every second.
  static const cooldown = Duration(seconds: 3);

  final _hits = StreamController<WatchHit>.broadcast();
  final _last = <String, DateTime>{};

  /// Hits for the UI (sound, notification, notice).
  Stream<WatchHit> get hits => _hits.stream;

  /// Whether at least one rule is armed.
  bool get armed => value.any((r) => r.enabled);

  Future<void> load() async {
    try {
      await _load();
    } finally {
      // Store only afterwards – otherwise an early project switch would overwrite the
      // server's rules with an empty list.
      _loaded = true;
      _follow();
      if (!_followingInstallation) {
        _followingInstallation = true;
        InstallationStore.instance.addListener(
          () => unawaited(followInstallation().catchError((Object e) => debugPrint('Wächter: $e'))),
        );
      }
    }
  }

  /// Known senders are knowledge about one installation (its individual addresses): they are stored
  /// per installation under this prefix, as `{rule id: [addresses]}`. The rules themselves apply to
  /// every installation; [value] carries the known senders of [_installation].
  static const _knownPrefix = 'watch_known_';
  String? _installation;
  bool _followingInstallation = false;

  /// The active installation; replaceable in tests.
  @visibleForTesting
  String Function() installationId = () => InstallationStore.instance.active.id;

  String _knownJson() => jsonEncode({
    for (final r in value)
      if (r.known case final known?) r.id: known.toList()..sort(),
  });

  /// Puts the known senders stored for the active installation into the rules. [first]: when no
  /// installation has its own yet (older version), the rules' known senders stay with the active one.
  Future<void> _applyKnown(SharedPreferences prefs, {required bool first}) async {
    final id = installationId();
    _installation = id;
    final key = '$_knownPrefix$id';
    final raw = prefs.getString(key);
    if (raw == null && first && !prefs.getKeys().any((k) => k.startsWith(_knownPrefix))) {
      await prefs.setString(key, _knownJson());
      return;
    }
    var stored = const <Object?, Object?>{};
    try {
      if (raw != null) stored = jsonDecode(raw) as Map;
    } on Object catch (e) {
      debugPrint('Bekannte Sender nicht lesbar: $e');
    }
    value = [
      for (final r in value) r.watchesSenders ? r.copyWith(known: WatchRule._knownOf({'known': stored[r.id]})) : r,
    ];
  }

  /// After switching the installation: its own known senders, and senders reported in the
  /// previous one alert again here.
  @visibleForTesting
  Future<void> followInstallation() async {
    if (!_loaded || Addon.embedded || installationId() == _installation) return;
    final prefs = await SharedPreferences.getInstance();
    if (installationId() == _installation) return;
    await _applyKnown(prefs, first: false);
    _alerted.clear();
    await _save();
  }

  Future<void> _load() async {
    _installation = installationId();
    await ServerFeatures.instance.loadLast();
    // In the add-on the server's rules apply – the same for all browsers.
    if (Addon.embedded) {
      try {
        final shared = await InstallationStore.instance.storage.read(serverPath);
        if (shared != null) {
          final rules = (jsonDecode(shared) as Map<String, Object?>)['rules'] as List? ?? const [];
          // One broken entry (another device may store its own) does not take the others along.
          value = [for (final j in rules) ?WatchRule.tryParse(j)];
          return;
        }
      } on Object catch (e) {
        debugPrint('Wächter im Add-on nicht lesbar: $e');
      }
    }
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return;
    try {
      value = [for (final j in jsonDecode(raw) as List) ?WatchRule.tryParse(j)];
    } on Object catch (e) {
      debugPrint('Wächter nicht lesbar: $e');
    }
    await _applyKnown(prefs, first: true);
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    // Older versions read the known senders from the rules: there, those of the active installation.
    await prefs.setString(_key, jsonEncode([for (final r in value) r.toJson()]));
    await prefs.setString('$_knownPrefix${_installation ?? installationId()}', _knownJson());
    await share();
  }

  /// The project (types, names) and the tier determine what the server may check.
  void _follow() {
    if (_following || !Addon.available) return;
    _following = true;
    void again() => unawaited(share().catchError((Object e) => debugPrint('Wächter: $e')));
    CatalogStore.instance.addListener(again);
    Plan.instance.addListener(again);
    // A server that learns (or loses) a check kind: hand the rules over again.
    ServerFeatures.instance.addListener(again);
  }

  /// Rule with a description for the notification and a checkable form; without
  /// the watcher tier, without [WatchRule.serverCheck] (the server then does not check it).
  static Map<String, Object?> _serverEntry(WatchRule r, {required bool allowed}) {
    final name = r.watchesSenders ? null : CatalogStore.instance.info(r.address)?.name;
    return {
      ...r.toJson(),
      'label': r.describe(),
      if (name != null && name.isNotEmpty) 'name': name,
      if (allowed) 'check': ?r.serverCheck(),
    };
  }

  /// Stores the rules on the add-on or box so they take effect there even without
  /// the app open and arrive as notifications.
  Future<void> share() async {
    if (!_loaded) return;
    // Switching the installation: the rules still carry the previous one's known senders.
    if (!Addon.embedded && _installation != null && _installation != installationId()) return;
    final allowed = Plan.instance.allows(Feature.watcher);
    final server = <String>{};
    final rules = [for (final r in value) _serverEntry(r, allowed: allowed)];
    for (final r in rules) {
      if (r['check'] != null) server.add(r['id']! as String);
    }
    _serverRules = server;
    if (!Addon.available) return;
    final text = jsonEncode({'rules': rules});
    if (text == _shared) return;
    if (Addon.box case final box?) {
      // A box paired through a foreign link gets nothing before the user agreed.
      if (!await BoxProjectConsent.allowed(box)) return;
      _shared = text;
      await Addon.putFile(serverPath, utf8.encode(text));
    } else {
      _shared = text;
      await InstallationStore.instance.storage.write(serverPath, text);
    }
  }

  Future<void> add(WatchRule rule) async {
    value = [...value, rule];
    await _save();
  }

  Future<void> replace(WatchRule rule) async {
    value = [for (final r in value) r.id == rule.id ? rule : r];
    await _save();
  }

  /// Puts [rule] back at [index] (clamped), e.g. to undo [remove]. A rule that
  /// is already there stays once (Undo tapped twice).
  Future<void> insert(int index, WatchRule rule) async {
    if (value.any((r) => r.id == rule.id)) return;
    value = [...value]..insert(index.clamp(0, value.length), rule);
    await _save();
  }

  Future<void> remove(String id) async {
    // A rule set up again starts afresh: every still unknown sender reports once more.
    _alerted.remove(id);
    value = [
      for (final r in value)
        if (r.id != id) r,
    ];
    await _save();
  }

  /// Whether there is already a rule for [address].
  WatchRule? forAddress(int address) {
    for (final r in value) {
      if (r.address == address && !r.watchesSenders) return r;
    }
    return null;
  }

  /// The rule reporting new senders, if there is one (the app offers one only).
  WatchRule? get senderRule {
    for (final r in value) {
      if (r.watchesSenders) return r;
    }
    return null;
  }

  /// Whether [source] would alert as a new sender (detail sheet: "mark as known").
  bool isNewSender(int source, {Set<int> own = const {}}) => senderRule?.isNewSender(source, own: own) ?? false;

  /// Adds [addresses] to the known senders of every new-sender rule (from an alert, the detail
  /// sheet or "learn current senders"). Returns how many were new.
  Future<int> markKnown(Iterable<int> addresses) async {
    var added = 0;
    final next = <WatchRule>[];
    for (final r in value) {
      final known = r.known;
      if (known == null) {
        next.add(r);
        continue;
      }
      final more = {...known, ...addresses};
      if (more.length - known.length > added) added = more.length - known.length;
      next.add(more.length == known.length ? r : r.copyWith(known: more));
    }
    if (added == 0) return 0;
    value = next;
    await _save();
    return added;
  }

  /// Takes [address] off the known senders again: it alerts the next time it sends.
  Future<void> forgetKnown(int address) async {
    value = [
      for (final r in value)
        if (r.known case final known? when known.contains(address))
          r.copyWith(known: {...known}..remove(address))
        else
          r,
    ];
    for (final seen in _alerted.values) {
      seen.remove(address);
    }
    await _save();
  }

  /// Senders already reported per new-sender rule: each one alerts once, not on every telegram.
  /// Kept for the session only: after a restart a still unknown sender reports once more.
  final _alerted = <String, Set<int>>{};

  /// At most this many reported senders are remembered per rule (a wrong project on a big bus).
  static const _alertedMax = 4096;

  /// Checks an incoming telegram (from the live monitor). [server]: on the shared
  /// tunnel of the add-on or box – there the server checks the rules it can and
  /// reports them via [report]. [own]: individual addresses of our own connection(s), which
  /// never count as new senders.
  void check(Telegram t, TelegramLog log, {DateTime? now, bool server = false, Set<int> own = const {}}) {
    final at = now ?? DateTime.now();
    for (final r in value) {
      if (server && _serverRules.contains(r.id)) continue;
      if (!r.matches(t, log, own: own)) continue;
      _hit(r, t, at, fromServer: false);
    }
  }

  /// Hits reported by the server.
  void report(Iterable<String> ids, Telegram t, {DateTime? now}) {
    final at = now ?? DateTime.now();
    for (final r in value) {
      if (r.enabled && ids.contains(r.id)) _hit(r, t, at, fromServer: true);
    }
  }

  void _hit(WatchRule r, Telegram t, DateTime at, {required bool fromServer}) {
    if (r.watchesSenders) {
      // Once per sender instead of a cooldown: a new device that keeps sending rings once.
      final seen = _alerted.putIfAbsent(r.id, () => <int>{});
      if (seen.contains(t.source) || seen.length >= _alertedMax) return;
      seen.add(t.source);
    } else {
      final last = _last[r.id];
      if (last != null && at.difference(last) < cooldown) return;
      _last[r.id] = at;
    }
    _hits.add((rule: r, telegram: t, fromServer: fromServer));
  }
}

/// Throttles how loud a watcher gets per hit: sound at most every [soundEvery],
/// system notification (and vibration only with it) at most every
/// [notifyEvery] – a frequently sending address should not ring and buzz
/// constantly. The notice in the app comes with every hit.
class WatchAlertThrottle {
  static const soundEvery = Duration(seconds: 5);
  static const notifyEvery = Duration(seconds: 30);

  final _lastSound = <String, DateTime>{};
  final _lastNotify = <String, DateTime>{};

  /// What may sound when watcher [id] hits at time [now].
  /// [canNotify]: the app sends notifications itself here (not in the add-on,
  /// where the server does it).
  ({bool sound, bool notify, bool vibrate}) hit(
    String id,
    DateTime now, {
    required bool wantsSound,
    required bool canNotify,
  }) {
    bool due(Map<String, DateTime> last, Duration every) {
      final at = last[id];
      if (at != null && now.difference(at) < every) return false;
      last[id] = now;
      return true;
    }

    final notify = canNotify && due(_lastNotify, notifyEvery);
    final sound = wantsSound && due(_lastSound, soundEvery);
    return (sound: sound, notify: notify, vibrate: sound && notify);
  }
}
