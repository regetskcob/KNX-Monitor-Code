# Changelog

## 1.15.0

- Switching cycles count a quiet bus as observed, at night too: the app now
  knows when the bus was really recorded (the outages of the add-on or Box,
  signs of life of its own history). Only time without recording is left
  out, so the average per day and the projection no longer come out too high
  on installations without cyclic telegrams.
- Reliability: a short outage of the MQTT broker no longer stops the
  server, and the MQTT device reports "online" again after reconnecting.
  If other data fills the disk, the history is kept and a notification
  says so instead of deleting day after day. A missing server.json is
  restored from its backup, and retention waits until it is confirmed.
- Busclear Box: new boxes are read-only by default (`READ_ONLY=no` in
  knx-box.txt allows sending), the Wi-Fi is called "Busclear-Box-…", the
  clock is probed again every minute until NTP answers, the sign-in and
  pairing pages speak English too, and the app shows when the box runs on
  the SD card because the SSD failed.
- Dashboard charts are always available, whatever the app's plan.
- Switching the recording off over MQTT pauses it and reports it.
- AI access (MCP): values from the bus are marked as data.
- App: repeated KNX Data Secure telegrams no longer count as rejected,
  connecting fails clearly if the line drops during setup, known causes
  replace raw network errors, room deletion, clearing the monitor and
  removing watchers can be undone, every paid entry names its plan, no
  more capital letters in labels, and desktop shortcuts plus a macOS menu
  bar.

## 1.14.1

- Learned names: the app now writes them to the add-on or Box only if
  nobody changed them in between, and merges otherwise, so two devices
  teaching in at once no longer lose names.
- Watcher on new senders: known senders are kept per installation, and
  rules stay checked on the add-on or Box while no app is connected.
- Switching cycles count by data point type (also channels without
  "switch" in the name, no blinds or dimmers), skip days that cannot be
  read and treat long silence on the bus as not observed.
- Fixes in the scene inspector, "Who switched?", acknowledged hints, the
  distribution board documentation and the team features (roles,
  approvals, safe mode stops repeated sends).

## 1.14.0

- Project comparison: compare any two imported project states and see
  which group addresses and devices were added, removed or changed, with
  filters, search and a PDF for the customer on your letterhead.
- Switching cycles: how often each relay channel switches, from up to
  30 days of history, with a projection per year, how long an assumed life of
  100,000 cycles lasts at this rate, and warnings for flapping channels and
  heavy wear.
- Watcher on new senders: alerts once per individual address on the bus
  that is not in the project, with a list of known senders, "mark as known"
  and "take current senders". The app, the add-on and the Box check it.
- Acknowledge hints as intended: any hint in the analysis, the project check
  or a diagnostics package can be marked as OK with a reason. It leaves the
  counts but stays visible and is listed in the reports.
- Cause chain tools: a scene inspector (who reacts to which scene
  number, with which value and delay, and what changed after a teach-in),
  "Who switched?" for one address over the recording, 24 hours or 7 days, and
  response times over the long-term history.
- Device drawings are matched by manufacturer and order number from the
  project, so more devices get their own drawing.
- Home planner: `.knxplan` packages open the app from mail, messenger or
  files, with help in the app.
- Android: Wi-Fi is no longer required, so the app installs on devices with
  Ethernet only.
- Names learned by teach-in count everywhere in the add-on and on the Busclear
  Box: watchers, events, MQTT and InfluxDB export, reports and the MCP tools
  show them, not only alarm notifications. Learned device names fill in the
  sender names. Several devices teaching in the same installation merge their
  names instead of overwriting each other. The server refuses broken name
  files.
- Every telegram to MQTT
  ([#11](https://github.com/regetskcob/KNX-Monitor/issues/11)) is no longer a
  preview. Topics and fields stay as they are: new fields may be added,
  existing ones keep their name and meaning, so databases built on the stream
  keep working.
- Data export: a third Grafana template with InfluxQL queries for InfluxDB 1
  (and InfluxDB 2 with a database mapping), next to Prometheus and Flux.
- Docs: data export in Docker (port 9464 in bridge mode, scrape config), the
  Telegraf example keeps on/off values of DPT 1 as numbers, and the menu path
  Exports › Continuous › Data export.

## 1.13.0

- Operate from the device drawing: a chip "Operate" above actuator and push
  button drawings arms sending, a tap on a channel or key sends like a push
  button. Switching counts as done only when the status feedback follows;
  gates, doors, locks, alarms and central functions ask every time.
- New checks: a channel check for installers (switches each channel, checks the
  feedback, asks what reacted), a heating check per room in plain words, a
  handover check with the nine things the electrician hands over, locks (what
  is locked, by whom and since when), rooms with a switch per function, and
  before/after to see what changed on the bus.
- Teach-in: every address heard without a name is listed and can be named
  directly, also when the project is outdated; names, rooms and devices are
  prefilled from what is known.
- The menu is tidier: checks, troubleshooting, papers and setup each have a
  page of their own. The diagnostics package, backups and the handover package
  are step-by-step wizards.
- Acceptance protocol: records the project state the installation was checked
  against and the channel check per device.
- Filter with regular expressions (`re:`); the object list shows the last
  telegram per object.
- Recordings are safer: a running recording is saved in the background and
  when leaving the monitor, and ends with a save at 500,000 telegrams.
- Security and robustness: managing admin devices on `/pair` needs the box
  password, keys never go to a box over plain HTTP, the box switches to HTTPS
  with its pinned certificate after pairing, routing losses reported by the
  router show as a notice, connecting can be cancelled.
- Box and Docker: a health check restarts a hung server (a server that is still
  tidying up its history before it listens is left alone).
- Fixed: the demo could replace saved results of the real installation in the
  channel, handover and lock checks; underfloor heating counted as a floor
  sensor; gates such as "Hallentor" did not ask before switching; an empty bus
  monitor frame raised an error.

## 1.12.0

- DALI through KNX ([#6](https://github.com/regetskcob/KNX-Monitor/issues/6)):
  Busclear shows what a KNX-DALI gateway reports on the bus: faults per
  luminaire, the state of emergency converters and their test results, with
  profiles for ABB and MDT gateways. Faults raise alarms, and the test log of
  the emergency lighting is available as a PDF. Busclear only listens; it never
  addresses or commissions DALI devices.
- Health check for Home Assistant
  ([#12](https://github.com/regetskcob/KNX-Monitor/issues/12)): with the new
  option "Health check for Home Assistant" (`health_check`; Docker and box
  `HEALTH_CHECK=true`) the server runs the rules that need only the recording
  and the project, once a day and on request. It never sends on the bus. The
  Busclear integration 1.3.0 brings the service `knx_monitor.run_health_check`
  and the sensors "Health" and "Health findings". Off by default.
- Events without the Supervisor: the integration now gets watcher events and
  triggers from a Busclear Box or a Docker container too, over a channel of its
  own.
- Every telegram to MQTT
  ([#11](https://github.com/regetskcob/KNX-Monitor/issues/11)): the stream can
  be set in the app (Exports › Continuous › Data export) without restarting
  the add-on:
  filter, raw data, last value per address. The MQTT device in Home Assistant
  has a switch to pause the stream and sensors for sent and dropped telegrams.
- Pairing is safer: the pairing page shows a one-time code instead of the key
  itself (valid ten minutes), a device is no longer paired over plain HTTP to
  an address on the internet, and the lock after wrong attempts survives a
  restart. Apps up to 1.11.2 cannot use the code link; for them tick
  "Schlüssel direkt anzeigen" (show the key directly) on the pairing page. A name such as `nas.fritz.box` over HTTP
  is refused: use the IP address, a `.local` name or HTTPS.
- Busclear Box and Docker: one backup of the whole server (all installations
  with history, projects, settings) as a ZIP file, and restoring it; in the
  box settings of the app or in the browser on the pairing page. Keys and
  passwords are encrypted with a backup password; history and projects are
  readable, so keep the file safe.
- Tap points
  ([#8](https://github.com/regetskcob/KNX-Monitor/issues/8)): cards with the
  bus load per tap point, a column "Seen at" in the wide telegram table,
  search with multiple selection, and recordings keep the names of the
  tap points and their gaps.
- Bus on the floor plan: telegrams light up points on your floor plan, silent
  devices stand out; in the app, in the add-on and as a dashboard card.
- For electricians
  ([#5](https://github.com/regetskcob/KNX-Monitor/issues/5)): acceptance protocol
  with standard, project number, warranty start and photos of defects; a
  maintenance report whose health item runs the check and takes over its
  result; a reply to the customer's fault report; follow-up handover packages
  that update an installation instead of duplicating it; customer records for
  a second device as a password-protected file; project states with the period
  they were valid; import of older recordings and ETS telegram files.
- Wide windows: more than twenty pages (data export, customer records, company,
  handover package, watchers, Home Assistant export, teach-in, installation report,
  backup and others) use the width on tablets, Mac and desktop with columns and
  cards instead of a narrow list. The phone layout stays.
- Mac: the window has no title bar of its own any more.
- "Telegrams today" starts with the day's recording after a restart instead of
  zero.
- Senders in bus monitor, diagnosis and commissioning open the device sheet;
  lines can be tapped to show the line in the monitor. A single byte without a
  known type is shown as a raw value only.
- Fixed: on large phones the hint "No group addresses" above the overview
  squeezed its text into one letter per line and pushed the overview off the
  screen. A long value in the live column beside the overview ran out of its
  row. The customer records failed to open when an installation was listed
  twice.
- Demo house: every command gets its status feedback.

## 1.11.2

- "Stopped sending" only after a long silence: the repair in the Busclear
  integration now needs at least twelve hours without a telegram, however
  short the address's usual interval is. A presence detector that is quiet
  for an hour or a night is no longer reported. The hours can be set: option
  "Stopped sending after (hours)" (`silent_after_hours`; Docker and box
  `SILENT_AFTER_HOURS`).
- Time the recording did not cover no longer counts as silence. After a pause
  of the recording, a lost connection or a restart, cyclic addresses were
  reported as silent although nothing had been recorded at all.
- Quick start as PDF, also for people new to KNX:
  <https://busclear.de/schnellstart/busclear-quick-start.pdf>.

## 1.11.1

- Fixed: on a phone the overview could not be scrolled once the card "Last 7
  days" was there. The card stood above the list and took the whole screen. It
  now scrolls with the overview.
- The card "Last 7 days" can be collapsed to its headline, hidden for the
  current week, or switched off. It comes back with the switch "Weekly overview
  in the overview" in the menu "More". The choice is kept per device.
- Connecting: the connection type comes before gateway and port. With "Home
  Assistant", routing or the KNX HAT the two fields are gone, because they are
  not used.
- KNX RF: radio lines from the project (ETS, XKNX Editor, Home Assistant) are
  marked as radio in the topology, and radio devices no longer count as "no
  telegram" in the weekly overview: a battery-powered transmitter only speaks
  when it has something to say. Signal strength and battery state per radio
  device are up for a vote:
  [#13](https://github.com/regetskcob/KNX-Monitor/issues/13). Import the
  project again to get the marking.

## 1.11.0

- Fewer false "stopped sending" alerts: group addresses that send in bursts
  (dimming, blinds while moving, switching with status feedback) no longer
  count as cyclic. This affects the repair in the Busclear integration and the
  app's health check. The hourly check now reads only the current day and keeps
  the completed days, which matters on a very busy bus.
- Keep last value per address
  ([#11](https://github.com/regetskcob/KNX-Monitor/issues/11)): the new option
  "Keep last value per address" (`mqtt_retain_values`; Docker and box
  `MQTT_RETAIN_VALUES=true`) also sends each new value to
  `knx_monitor/value/<ga>`, retained, only when it changes. A dashboard or flow
  that subscribes later gets the current state at once. The documentation has a
  Node-RED example.
- Overview of the last seven days: the app shows a card "Last 7 days" with
  telegrams per day, bus load, repeats, recording time and the findings worth a
  look (several clocks, read storms, chatty addresses, silent devices, unknown
  senders, dropped connections). Also at `/api/summary`.
- Project against bus: the project check of the app now also uses the
  recording. It names devices that send where the project says they do not,
  commands whose status never answers, unanswered read requests, contacts and
  alarms stuck at 1 for days, presence detectors that trigger most nights, and
  suggests datapoint types for addresses without one.
- XKNX Editor: the add-on and the box read `.xknx` projects of the
  [XKNX Editor](https://github.com/XKNX/xknx-editor), also password-protected
  ones. "From Home Assistant" takes over the project the KNX integration has
  (uploaded there or sent from the editor). Findings can be handed to the
  editor as corrections and comments; nothing is programmed.
- AI access (MCP): AI tools such as Claude can read the recording, device
  activity, findings and the project check through `/api/mcp`. Read only, off
  by default, with its own token; switch it on in the app under Exports ›
  Continuous › AI access (MCP). On the box with its certificate the token is only
  accepted over HTTPS.
- Tap points ([#8](https://github.com/regetskcob/KNX-Monitor/issues/8)):
  - a tap point that is connected but hears nothing while the others deliver is
    reported as silent;
  - the time window for merging measures itself and widens after late
    arrivals (at most 2 s);
  - the availability log notes when a tap point was unreachable, and the
    recordings show it as a gap instead of a bus fault;
  - KNX Data Secure telegrams seen at a further tap point are decrypted like
    at the first one;
  - with tap points on several lines the topology checks the couplers' filter
    tables against the project;
  - the tap point on the sender's line counts as the origin (highest hop
    count), not the one that reported first: a kBerry reports about 40 ms after
    a KNX IP interface, so telegrams from its own line looked as if they came
    over the coupler;
  - the silence check and the weekly overview read the history in the
    background: before, the first check after a start held up the bus for a
    moment, and telegrams of that moment were listed twice.
- Bus load in percent as a key figure and chart template, next to telegrams and
  repeats; also on the dashboard card.
- Connection drops are written to the availability log at once, with their
  reason, also when the connection comes back within a minute.
- Busclear integration 1.2.0
  ([#12](https://github.com/regetskcob/KNX-Monitor/issues/12)): if a Busclear
  Box or container no longer accepts the key (device revoked or without admin
  rights), Home Assistant asks for a new pairing link instead of failing.
- Docker: with `PUID`/`PGID` the server hands the data folder to that user and
  drops root for good; the template sets 1000:1000. Telegrams from devices
  without admin rights go out as plain frames (low priority, hop count 6, the
  gateway as sender), and one ETS export runs at a time.
- The KNX protocol now comes from the open-source packages
  [knx](https://pub.dev/packages/knx) and
  [knx_io](https://pub.dev/packages/knx_io) on pub.dev.
- Texts: the box is the "Busclear Box" in English too. Its Wi-Fi name
  `KNX-Box-…` and `knx-box.local` stay.

## 1.10.0

- KNX Monitor is now **Busclear**, and the KNX box is now the **Busclear Box**.
  Same add-on, same features: your projects, recordings, settings and
  automations stay as they are. Existing entities keep their IDs
  (`knx_monitor_…`), the add-on slug and the MQTT topics stay the same, and the
  box keeps its Wi-Fi name `KNX-Box-…`. The website is now
  [busclear.de](https://busclear.de) (knx-monitor.de redirects), support mail
  support@busclear.de.
- Tap points ([#8](https://github.com/regetskcob/KNX-Monitor/issues/8)): up to
  eight connections per installation, e.g. one interface per line, merged into
  one history. The add-on and the box hold them (`taps` in the bus settings);
  each telegram keeps where it was seen first and the other sightings with
  offset and hop count. The app shows the lines as chips, a notice when one tap
  point drops, and the path through the installation in the telegram details.
- New add-on option "Installation ID" (`mqtt_installation`) for `inst` in the
  telegram stream; MQTT messages carry `taps` and `tap_names` (stable names,
  `main` for the normal connection) when there are further tap points.
- Every telegram to MQTT, traceability and raw data
  ([#11](https://github.com/regetskcob/KNX-Monitor/issues/11)): each message
  now carries `seq` (running number per server start, a gap means a lost
  message), `boot` (id of the server start), `inst` (installation id, or
  `MQTT_INSTALLATION`), `ts` (ISO 8601 UTC with microseconds), `hop` (hop
  count), `src_name` (device name of the sender from the ETS project) and
  `project` (state of the ETS project). New options "Send raw data too"
  (`MQTT_RAW=true`: cEMI frame, frame kind, priority, acknowledge request and a
  dedup `key`), "Raw data only" (`MQTT_RAW_ONLY=true`: without names, DPT,
  value and unit) and "Only these group addresses to MQTT"
  (`MQTT_FILTER=1/#,3/2/#,4/1/7`).
- Docker guide: the telegram stream variables (`MQTT_TELEGRAMS`, `MQTT_RAW`,
  `MQTT_FILTER` and the others) are now in the settings table. Every release
  now starts the published `compose.yaml` and the `docker run` example, and
  checks that settings changed later apply on the next start.

## 1.9.10

- Preview for testers: every telegram to MQTT
  ([#11](https://github.com/regetskcob/KNX-Monitor/issues/11)). With the new
  add-on option "Every telegram to MQTT" (Docker and box: `MQTT_TELEGRAMS=true`)
  each group telegram goes as JSON to `knx_monitor/telegram/<main>/<middle>/<sub>`,
  with the receive time in ms, group address name, DPT, decoded value and unit
  from the ETS project. Off by default; see the documentation section "Every
  telegram to MQTT". KNX Data Secure telegrams are left out unless the option
  "KNX Secure telegrams to MQTT too" is on, and never when they cannot be
  decrypted; at most 500 telegrams per second. The app shows the stream's state
  and the reason for left-out telegrams under Tools › Data export.
- Home Assistant integration 1.1.0 ([#2](https://github.com/regetskcob/KNX-Monitor/issues/2)):
  event entities for watchers and alarms, a device trigger per watcher, device
  conditions (bus connected, recording on, alarm open, low space) and a repair
  when a group address that usually sends regularly goes silent ("Ignore" hides
  it until the address sends again). Without Supervisor (Home Assistant
  Container) the integration connects to a KNX box or the Docker container
  through a pairing link with "Manage". Needs this add-on version for the new
  parts; older add-ons keep working with the old ones.
- KNX box: survives a power cut more cleanly
  ([#4](https://github.com/regetskcob/KNX-Monitor/issues/4)). Without a
  real-time clock the clock starts from a stamp saved every 15 minutes instead of
  the date of the first boot; until the time is confirmed, nothing is packed or
  deleted by age. The system journal is kept, and the restart list shows why the
  server ended (out of memory, ended by the system, watchdog).
- Crash reports: after a crash the app shows a notice on every page and leads to
  the diagnostics package, where "Report as issue" opens a prefilled GitHub form
  with only version, platform, time and kind of crash. Tap the restart line to
  see the recent restarts with reason and gap.
- KNX box: new section "Raspberry Pi" in the box settings with the SoC
  temperature, its maximum since start, and warnings for under-voltage and
  thermal throttling.
- KNX HAT (kBerry): the bus monitor now counts frames the module saw but did not
  pass on (sequence gaps, ACKs without a data frame), and the app explains it:
  the kBerry leaves out about every second data frame in bus monitor mode, so use
  link layer mode for complete recording. Recovery after a module restart and
  115200 baud were tested on a real line.
- Security review for Docker: the UDP relay forwards only KNXnet/IP to gateway
  addresses, without `LAN_ACCESS` the container listens on localhost only (a
  reverse proxy on the same host needs `LAN_ACCESS=yes`), admin access is granted
  only with the password, "lock out all" also ends browser sessions, the first
  password needs 8 characters (`BOX_PASSWORD_FILE` for Docker secrets), and
  several ways for paired devices to delete history or stall the server are
  closed. The Docker template now starts read only (`READ_ONLY=0` to send) and
  uses HTTPS port 8443; Docker takes the host's time instead of a box clock.
  Details in the Docker README.
- KNX box and Docker: own login page in the browser with the password only,
  instead of the browser's dialog that also asked for a user name that did not
  matter. "Abmelden" on the pairing page ends the session, and the web app
  returns to the login page when the session has run out. Apps and tools such as
  curl log in as before.
- Hints in a telegram's detail sheet, findings, security notes, address, name
  and product in the device sheet and the details for an issue report can be
  selected and copied, for example for a question in a forum.

## 1.9.9

- Docker: `LAN_ACCESS` now applies on every start. Setting `LAN_ACCESS=yes` after
  the first start used to have no effect. Messages, the login dialog and the
  settings page speak of network access and the password instead of the box
  Wi-Fi, which does not exist in Docker. On start the log says whether only the
  host or the whole network can reach it.
- Alarms on the add-on and the KNX box use the names you corrected or taught in
  the app, not only the ETS project.
- The Home Assistant notification for findings says in plain words what is wrong,
  counts the ones not listed and links to the add-on page.
- Diagnostic and handover packages keep corrected group address names, so the
  tasks for the ETS survive opening the package elsewhere.
- Topology: devices with an address outside the project (for example the KNX HAT
  of a box on the factory address 15.15.255) appear on the gateway's line with a
  hint, instead of as an extra line with a missing coupler.

## 1.9.8

Security and load release, from an audit, a pen test and a load test with 30 days
of 100,000 telegrams each.

- History: the retention setting only accepts valid values. A negative value used
  to become 0 ("off"), which deleted the whole history.
- Faster with a long history: charts over 7 or 30 days and the statistics answer
  from a cache of completed days (20 viewers at once: 0.8 s instead of 9.6 s per
  chart; 30-day statistics: 0.07 s instead of 4.3 s). The web app is sent
  compressed and cached by the browser (2.3 MB instead of 7.9 MB, then nothing).
- KNX Box and Docker: changing the box password and locking out all devices need
  the current password. New device level "view only" when pairing: it sees
  everything and sends nothing to the bus. Paired devices only see the active
  installation and change only their own charts and watchers.
- Docker: the data folder is only readable by the container (keys and passwords
  were readable by every account on the host); "no LAN access" means the host
  itself; without BOX_PASSWORD the first start stops instead of inventing a
  password. The compose file drops capabilities.
- Robustness: limits for WebSocket messages, request bodies, logins and
  connections; unknown API paths answer 404, other methods 405; frames and
  ranges are checked before use. KNX IP Secure rejects an all-zero key exchange;
  Data Secure sequence numbers survive a restart.
- Integration (KNX-Monitor-HA 1.0.2): its services are for administrators only,
  the history export is streamed with a size limit, and only this add-on can
  announce itself.
- CSV exports open correctly in Excel (umlauts, negative numbers, times with
  offset). Group address names can be corrected in the app and returned to the
  ETS as an import file.

## 1.9.7

- New: the KNX Monitor integration for Home Assistant, installed through HACS
  (<https://github.com/regetskcob/KNX-Monitor-HA>). With the add-on running, Home
  Assistant offers it as "New device found: KNX Monitor": sensors and recording
  switch as on the MQTT device, device triggers, the services "Create report" and
  "Export history", a diagnostics download and repairs when the bus has been gone
  for 10 minutes or the disk is full. No MQTT broker needed; while the integration
  is set up, the add-on no longer announces the same entities over MQTT.
- The integration gets its own token and only a few endpoints of the add-on
  (`/api/ha/`); everything else stays reachable through Ingress only.

## 1.9.6

- Connection "Home Assistant": the add-on now fills gaps in its history from the
  telegram store of the KNX integration (Home Assistant 2026.7 or newer). After the
  first start you see what Home Assistant already recorded, and telegrams from an
  update or restart of the add-on are no longer missing. It goes back at most as far
  as the history's retention; telegrams both have are taken only once.
- Exports › History as ETS file › "Everything": the whole history as a zip with one
  ETS file per day. SpectrumKNX imports it in one go. Also on the KNX Box.
- Charts: choose Loaded, Today, 7 or 30 days. The longer periods come from the
  history of the add-on or box, thinned on the server so peaks stay visible; periods
  the history does not reach yet are hidden. A click pins the crosshair and offers
  "Comment here" right there; across several days it also names the day. Dashed line
  ends are explained below the chart.
- Overview: every card whose value can be shown over time has its history again,
  switching states (windows, lights) as a step line. The histories repaint less often.
- Activity bar: hovering shows the time of the bar under the pointer.

## 1.9.5

- The history can be downloaded as an ETS group monitor file (Exports › Continuous,
  today, 7 or 30 days), the format of the ETS, Home Assistant's KNX telegram store and
  SpectrumKNX. Importing a recording now also reads files from Home Assistant /
  knx-telegram-store, SpectrumKNX, ETS 6, Gira loggers and Node-RED knx-ultimate.
- The MQTT device "KNX Monitor" has new key figures for dashboards and automations:
  bus load in %, open alarms, last alarm (name and time), availability over the last
  24 hours, history size, free space and a low-space flag. New device triggers fire
  when the bus connection is lost or back. Existing entities stay as they are.
- New blueprints: "Bus load high" and "Recording space low".
- Under the hood: the KNX protocol code of app and add-on (addresses, cEMI, datapoint
  types, KNX Secure) now lives in one shared package instead of two copies.

## 1.9.4

- KNX Monitor is now open source under GPLv3:
  <https://github.com/regetskcob/KNX-Monitor-Code>. Everything the server sends to the bus
  passes one file there (`ha-addon/knx_monitor/server/lib/src/read_only.dart`).
- New option `read_only`, on by default: the server sends nothing to the bus, neither
  from the app nor through its relay, not even read requests. Recording and evaluations
  keep running. Turn it off in the add-on configuration to write or request values.
  Docker and the KNX Box get the same with `READ_ONLY=1` (off by default there).
- Dark mode: outlines have a little more contrast.
- Packing a finished history day survives a power cut without losing or duplicating
  telegrams.

KNX Box, with its next image:

- The setup also prepares the serial port for the kBerry on a Raspberry Pi 3 (not yet
  tested on hardware), and USB serial adapters are allowed as bus interface.
- With LAN access off, the box refuses every new connection over the cable (also SSH and
  the Prometheus export), not only the web app.
- kBerry: a telegram that nobody on the bus acknowledged is reported as failed.

## 1.9.3

- New interface: a green status box above overview, details and live, cards in a grid,
  a write button in the header and a live list that leads with the address and name.
- The menu is sorted by task, with icons, and evaluations now stand on their own.
- The communication map shows devices in layers and zoom levels. A device without
  links is marked in the full map.
- Topology and project check open faster, device drawings appear one by one.
- The Home Assistant configuration now lives only here in the add-on, not in the apps.

## 1.9.2

Add-on, KNX box and Docker:

- A malformed frame from a client or a forged gateway packet can no longer stop the
  server.
- Reports and data export no longer send to link-local or cloud metadata addresses.
- Recording checks the free disk space. When it gets tight the oldest days go first
  (today stays); if that is not enough, recording pauses and the app says so. It
  resumes by itself. History is now forced to disk every 30 seconds instead of every
  5, which is easier on SD cards: a power cut can cost up to 30 seconds.

KNX box and Docker:

- Devices paired through the QR code on `/pair` can read and send group values, but
  no longer read the keyring, change the bus connection, project or history, restart
  or program devices. Devices paired with the box password keep all rights.
- Revoking a device or changing the password closes its open connections at once.
- A device token no longer resets failed password attempts, and non-admin devices can
  no longer test a guessed Secure password.
- The health check `/healthz` answers without a login and without any data.
- Password checks are limited per address, so many parallel attempts cannot slow down
  the box.
- HTTPS with your own certificate (`TLS_CERT`, `TLS_KEY`, `TLS_PORT`).
- Docker: the template now uses a fixed version and answers only on the host by
  default; set `LAN_ACCESS=yes` for your network.
- Images and box files are signed (cosign), box releases carry checksums.

KNX box:

- A new box asks for your own password first; the one on the sticker only pairs and
  changes the password. Afterwards it disappears from the SD card, as does the Wi-Fi
  password once you change it in the app (new). Updated boxes are asked, not locked.
- Forgot a password: put `knx-box-reset.txt` on the SD card and restart.
- HTTPS with the box's own certificate; newly paired apps verify exactly this
  certificate. Apps paired earlier keep working over HTTP until you pair them again.
- The system log is limited to 64 MB.

## 1.9.1

- Recording without a known clock stays visible as "without time" after a
  restart and is removed by the retention like any other day.
- A day is no longer overwritten when the clock jumped while it was being
  packed.
- Project and keyring are checked when the app reconnects to a box.
- Checking the box password no longer blocks the server and the recording.
- Stopping no longer hangs on an unresponsive KNX HAT and is no longer counted as
  an unexpected restart.

## 1.9.0

- Beginners: teach in your installation without an ETS project; without
  expert mode the live list shows every telegram as a sentence.
- New: connection help, a status light with weekly report and "Learn KNX".
- Cause chain and reaction times, in plain sentences without expert mode.
- Home Assistant: the generated KNX configuration can now suggest devices.
  Plus a security check, a device inventory and a forum package.
- Project check with new rules (multiple read responses, addresses without
  sender or receiver, crowded lines, unfiltered main groups 14/15, missing
  names or types, central off/on) and "Tasks for ETS" as list, PDF and ETS
  import (preview).
- Electricians: ring-through test with sound acknowledgement, signed acceptance
  report, and a fault hunt that catches sporadic faults over days.
- Dashboard chart cards with templates and bus figures.
- Neutral front view for actuators without a manufacturer graphic.
- Resilience: settings and installation files are restored from backups if
  damaged; the KNX box rolls back an update that does not start.
- Connecting to another gateway switches the continuous recording and fault
  hunt only once the new connection works; a failed attempt keeps the old one.
  The connection help now appears in the add-on too.

## 1.8.4

- Nothing changes for Home Assistant users.
- KNX box (preview): the box can now connect to the KNX line directly through
  the Weinzierl kBerry plug-on module, without a KNX/IP gateway. Choose
  "KNX-HAT (kBerry)" as the connection mode (expert mode); a bus monitor mode
  with acknowledgements is available too.
- KNX box: the browser no longer asks for the password again on every
  "Connect", and the monitor now opens in Safari and on iPad/iPhone. Any user
  name works when signing in, only the box password counts.
- KNX box: the box now starts without a USB SSD (data then stays on the SD
  card), and with an SSH key set, the maintenance account can use sudo.
- KNX box: connection texts on the box say "Box" instead of "Add-on".

## 1.8.3

- New introduction on the connect screen: three chapters (basics,
  analysis, expert mode) with real views in the demo house. In the add-on and
  on the KNX box all three run in one go, and the last card opens the demo
  house. The button stands out as long as a chapter is unseen.
- Device sheet: the action buttons no longer wrap on narrow phones; they sit
  side by side while they fit, otherwise one below the other.
- KNX box (preview): the printable case is now a single slim variant for
  Pi 3B to 5 with the kBerry, with a module bridge, a USB cover, an
  optional base for DIN rails and test prints for the heat-set inserts and
  the lid. Print it at 0.2 mm layer height.

## 1.8.2

- Nothing changes for Home Assistant users.
- KNX box (preview): prepared for a direct connection to the KNX line with the
  Weinzierl KNX BAOS 838 kBerry plug-on module for the Raspberry Pi. The
  image frees the serial port for the module, and the box settings in the app
  can test it: response, supported modes, telegrams and a bus monitor with
  acknowledgements. Recording keeps running over IP for now.
- The box page has a guide for tinkerers and a printable case with a variant
  for the kBerry (both previews, not yet tested on real hardware).

## 1.8.1

- Nothing changes for Home Assistant users.
- KNX Monitor also runs as a Docker container without Home Assistant (for
  example next to ioBroker, on a NAS or Proxmox): one image for amd64 and
  arm64, `ghcr.io/regetskcob/knx-monitor`, with a password and optionally
  MQTT. Instructions in the repository under `docker/`.
- MQTT: every value is also published as its own topic, and the broker can be
  set through environment variables outside Home Assistant.

## 1.8.0

- Automations: the add-on fires the events `knx_monitor_watcher`,
  `knx_monitor_alarm` and `knx_monitor_bus`, also without an open browser.
  Three blueprints to import with one click are linked in the documentation.
- With an MQTT broker (Mosquitto) the add-on appears as the device
  "KNX Monitor": bus connected, recording switch, telegrams per minute and
  today, repeats, last telegram, event entities and device triggers for each
  watcher and for alarms and faults.
- New options `alarm_notifications` and `watcher_notifications`: turn the
  notifications off if you notify through your own automations.
- If the KNX integration is set up, the add-on suggests sharing its
  connection instead of taking an own tunnel slot.
- The menu shows the version of the app and the add-on; diagnostics packages
  include the add-on version, screen size and time zone.

## 1.7.9

- After a dropped connection, for example while the Home Assistant app was in
  the background, the view fetches the missed telegrams from the recording
  instead of continuing right after the old ones.
- Activity bar "today": the rest of the day is a plain line instead of
  looking like a gap in the recording.
- Details: the history shows the latest 40 values; full screen shows all of
  them and scrolls.
- KNX box built from this version: the same fixes.

## 1.7.8

- Fixed: the add-on page stayed blank since 1.7.1. It starts again.
- Statistics: load peaks and heatmap cells filter the monitor by time (new
  filter term `time:`, e.g. `time:14:05-14:10`); in English, sender filters
  use `from:`.
- Health check shows its progress while reading and the expected duration
  next to "Check now".
- Overview without an ETS project: guessed date and time values are shown
  large, the raw bytes small below.
- Long values in the history wrap instead of running out of the details.
- KNX box built from this version: the same fixes, its web page starts again.

## 1.7.7

- Nothing changes in Home Assistant.
- KNX box built from this version: the printable sheet has two labels of the
  same size, label 1 for the app on top of the box and label 2 with the
  Wi-Fi on the bottom.

## 1.7.6

- Nothing changes in Home Assistant.
- KNX box built from this version: after the first start the SD card holds
  one printable sheet per language (knx-box-de.pdf, knx-box-en.pdf) with the
  label to cut out, Wi-Fi code, passwords, the link for the Linux app and the
  next steps.

## 1.7.5

- Comments on telegrams, charts and recordings, with up to three
  screenshots each. Telegram lists flag commented addresses; all comments are
  listed under Tools › Comments.
- Timeline for recordings: one lane per group address, drag and zoom, tap a
  telegram to comment on it.
- "Report a problem": start, reproduce the fault, tap "It happened now" each
  time, then send the diagnostic package to your electrician.
- Opening a diagnostic package shows findings: the problem with screenshots,
  automatic hints (connection, Secure, repeats, unanswered reads, outages),
  comments and the busiest addresses.
- One page for all exports: telegrams as PDF, CSV or ETS file, reports (bus
  statistics, health check, commissioning log), a combined ZIP and the last
  exports to share again.
- PDFs are built in the background and break long tables across pages;
  large health reports no longer freeze the app.
- KNX box built from this version: reachable only in its own Wi-Fi by
  default; access over the network cable can be turned on in the app.

## 1.7.3

- The add-on links to its website knx-monitor.de, with support, privacy
  policy and FAQ.

## 1.7.2

- Actuators of all manufacturers use the app's own drawing again. Device
  graphics that were only meant for testing are no longer included.

## 1.7.1

- Topology and device, coupler and actuator details use far less CPU in the
  add-on: no animations, drawings refresh at most once per second.
- Diagnostic package contains the whole session instead of the last 5000
  telegrams shown, and can use days from the long-term history as source.
- Chart tiles show values over time like the full-screen chart, on/off values
  as narrow bands.
- Dialogs, favourites and pins look clearer; the web app starts in the colours
  of the splash screen.

## 1.7.0

- Watchers run in the add-on: they keep working without an open browser and
  send a Home Assistant notification (also as push with `notify_service`).
  Watchers are stored in the add-on and shared by all browsers.
- Bus monitor works next to the add-on: the add-on hands its tunnel over while
  the bus monitor is open (before, the gateway reported no free tunnels).
- Switching away from the KNX Monitor panel and back keeps the last values and
  telegrams instead of starting empty.
- ETS project import shows its progress and opens password-protected ETS5
  projects faster.
- Topology stays smooth with long recordings.
- Charts: on/off values get a row of their own; charts can be prepared with
  project addresses that have not sent yet; "free selection" is gone.
- Project check uses two columns on wider screens.
- Sidebar starts with the overview.

## 1.6.0

- Topology: lines, couplers and devices as a tree with a detail area; line
  couplers, power supplies, actuators, push buttons, presence detectors,
  weather stations and smoke detectors are drawn like the real devices, with
  status LEDs and telegram pulses on the bus cable.
- Switching objects can be sent as 0/1 directly from the object list and the
  topology.
- Project import reads the flags of the communication objects (C R W T U);
  the project check compares the ETS project without any bus traffic.
- Group objects of ETS modules get the right object numbers.
- Import your ETS project once more to see the flags and the corrected
  object numbers.
- Values without a project: 3- and 8-byte values are shown as date and time.
- Bus monitor on narrow screens: value below the destination, full raw data,
  tap a sender to filter the list.
- Very wide screens show the live list as a column next to the overview.
- Diagnostics package for support: error report, recording, project and
  technical details as a ZIP, without personal data.
- Data is now stored per installation; existing data moves into the first
  installation automatically at start.

## 1.5.1

- Security: the add-on's own files – the bus connection with the IP Secure
  passwords and the access data of the KNX box – are no longer reachable
  through the add-on's file store. Projects, recordings and history are
  unaffected.

## 1.5.0

- New look: KNX Monitor now uses Horizont, the design system it shares with
  the other regetskcob projects. Inside Home Assistant the add-on takes Home
  Assistant's neutral colours, so it sits calmly in its frame; the green
  accent, the type and the lines stay.
- New icon: a bus terminal on the green bus cable.
- Values, addresses and times are set in a monospaced font; every status
  shows a glyph and a word, not just a colour.
- Telegram types are letters on a tint: W in the accent, R amber, A blue.
- From 600 px the menu is a sidebar on the left that can be shown and hidden.
- Recordings: a long press on record keeps the last 10 seconds; before a
  replay you can change values, remove telegrams and save the edit as a copy.
- Charts are saved per installation and show up as their own section on the
  overview; addresses are picked like on the dashboard.
- Expert mode (on by default in the add-on) gathers the workshop tools and
  can replay a recording onto the bus after an explicit confirmation; the
  live list shows the hop count for each telegram.
- Search sits in the title bar, the quick filters are one Filter button
  with counts, and the commissioning filters fit in one row.

## 1.4.0

- Quick filters such as "Unanswered" now also work in the overview and
  objects: an address matches if any of its telegrams does.
- Room numbers such as "OG K1" in ETS names are recognised, so objects are
  grouped by the right room.
- Dialogs now match the look of the rest of the app.
- The "Newest" marker stays visible while scrolling.
- More robust saving: catalogue, commissioning and settings are written
  safely, so an interrupted write no longer leaves an empty file.

## 1.3.0

- New: continuous recording. The add-on keeps one bus connection open on its
  own (also without an open browser), reconnects immediately after dropouts
  and writes the history itself. All open views share this one tunnel.
- New: connection types UDP or TCP tunnel, fixed tunnel address with
  fallback, KNXnet/IP routing, KNX IP Secure, and a Home Assistant mode that
  reads the telegrams of the KNX integration without its own tunnel.
- New: KNX Data Secure – import the ETS keyring; secured telegrams are
  decrypted live and in the recording.
- History: finished days are compressed, size limit, write interval,
  availability log that explains gaps (bus disconnected vs. add-on not running).
- Alarm notifications now come from the add-on itself, also without a browser.
- Long-term statistics: activity heatmap, busiest addresses and senders.
- Expert mode is on by default in the add-on.

## 1.2.0

- New: "Health" tool – reads known status addresses, reports newly silent
  addresses, cycle watchdog, plausibility, DPT check per sender, bus quality.
- New: commissioning checklist with notes and PDF report.
- The communication map starts with an overview of all addresses and devices.
- Senders/receivers from the ETS project based on communication flags,
  tunnel addresses shown separately in the topology.
- Thousands separators, kW/kWh, average values and step lines in the overview.
- Prebuilt images for amd64 and aarch64.

## 1.1.0

- Alarm notifications via Home Assistant, bus monitor, topology.

## 1.0.0

- Initial release.
