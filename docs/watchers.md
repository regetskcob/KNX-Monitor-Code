# Watchers

A watcher alerts with a sound and a notification when something happens on the
bus. The app keeps the rules (`lib/model/watch_rules.dart`); with the Home
Assistant add-on or the Busclear Box they are also stored next to the project as
`watch_rules.json`, where the server (`ha-addon/knx_monitor/server/lib/src/watchers.dart`,
the same code on the box) checks them without an open app and sends Home
Assistant notifications and the `knx_monitor_watcher` event
([event-channel.md](event-channel.md)).

## Kinds

| Kind | Fires on | Check handed to the server |
|---|---|---|
| Group address | every write/response to the address, optionally with a value comparison | `any`, `values` (raw values), `num` (numeric comparison) |
| Flags | flags of a diagnostic datapoint, e.g. DALI faults ([dali.md](dali.md)) | `bits` |
| New senders | a telegram from an individual address that is neither in the project nor known | `senders` |

## File format

```json
{"rules": [
  {"id": "m3k2", "address": 2563, "sound": true, "enabled": true,
   "label": "1/2/3", "name": "Outdoor lights", "check": {"any": true}},
  {"id": "m3k9", "address": 0, "value": "senders", "sound": true, "enabled": true,
   "title": "Neue Sender", "label": "Neue Sender",
   "senders": {"known": [4357, 4610]},
   "check": {"senders": {"known": [4353, 4357, 4610]}}}
]}
```

- `senders.known` is the list the user maintains (marked known, learned as a
  baseline); `check.senders.known` is what the server compares against: that
  list plus every device of the loaded project, since the server has no device
  list of its own. The app rewrites the file when the project changes.
- Rules without `check` are checked by the app only (older server, value that
  cannot be enumerated, no watcher tier).

## New senders

The rule alerts once per sender, not on every telegram, and without the
per-rule dead time of the other kinds, so a second new device right after the
first is not swallowed. Reported senders are remembered while the app or the
server runs (at most 4096 per rule); after a restart a sender that is still
unknown reports once more. Read requests count: a foreign device that only
asks is still a new sender. Never reported:

- telegrams the app or server sent itself,
- the individual addresses of our own interfaces: the app's tunnel, every tap
  point of a multi connection, and on the server the main connection (tunnel,
  kBerry, KNX HAT) and its tap points ([tap-points.md](tap-points.md)),
- devices of the project or learned devices, and the known list.

Actions:

- **Mark as known** in the in-app alert and in the detail sheet of a telegram
  from a new sender. The notification on the phone or in Home Assistant keeps
  one id per rule, so further new senders replace it instead of stacking up.
- **Known senders** on the watcher page: remove single entries (the sender
  alerts again the next time it sends) or take over the senders heard since
  connecting.

Without a project the rule knows no devices. The template then switches
"take current senders as known" on and refuses to create the rule while no
sender was heard: otherwise every device would alert once. Telegrams of the
Home Assistant KNX integration (add-on mode without its own tunnel) come from
Home Assistant's own tunnel address; mark it as known after the first alert.

## Compatibility

Every rule is stored with a group address so older apps can read the file. A
new-sender rule uses the broadcast address `0/0/0` and the value `senders`,
the same trick as the flag rules (`value: "bits"`): an older app sees a value
comparison that no decoded value contains and never fires, instead of firing
on every telegram. An older server skips a `check` kind it does not know.

The server lists the check kinds it knows in its status (`features`:
`bitsCheck`, `sendersCheck`). The app hands a `senders` check only to a server
with `sendersCheck` and checks the rule itself otherwise (live monitor, own
interfaces from the tunnel and the server's tap points).
