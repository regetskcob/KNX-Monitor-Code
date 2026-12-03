# Switching cycles per relay channel

"Switching cycles" (`lib/ui/switch_cycles_screen.dart`,
`lib/model/switch_cycles.dart`) counts how often each channel of a switch
actuator turns on and off, projects the rate to a year and compares it with an
assumed relay life. It is a Plus feature (`Feature.switchCycles`), like the
statistics and the load values, and opens from the tool menu (analyse) or from
the device sheet of a switch actuator. The view only reads telegrams that were
on the bus anyway; it gets no tunnel and requests nothing.

## Which channels count

A channel counts when all of this holds:

- the device is a DIN rail device (`shapeOf` is `DeviceShape.din`) and its
  product name does not say logic module, gateway, interface, DALI,
  controller, timer, coupler or power supply;
- the channel is a switching channel (`ChannelKind.switching`), so dimming,
  blind and heating channels stay out;
- it has a switching object (DPT 1) that receives and is not a lock or enable
  object (`lockSense`).

The channel state comes from the status feedback the actuator sends, because
it reports what the relay really did, central and scene commands included.
Without a status feedback in the project, all switching commands of the channel
make up one shared state, so "central off" after "kitchen off" is not counted
twice. A central address linked to several channels switches each of them.

Products named electronic, triac, semiconductor, dimmer or heating actuator
are counted, but get no relay life (`ContactKind.electronic`).

## Counting

- A change 0 → 1 or 1 → 0 is one switching operation. Equal values in a row
  (repeated telegrams, cyclic sending, read responses with the same value) do
  not count, and neither do read requests.
- The first value of a channel only sets its state.
- If the whole bus is silent for more than six hours (`CycleRules.gap`), the
  app was most likely not listening: that time does not count as observed and
  the state of every channel is unknown afterwards. A change across such a gap
  is not counted.
- Sources: the last 30 days of the long-term history (`CycleRules.historyDays`),
  read one day at a time, followed by the telegrams of the running capture that
  are newer than the history.

## Projection and assumptions

| Figure | Rule |
| --- | --- |
| Average per day | switching operations / observed time, from 24 h of observation (`CycleRules.minObserved`) |
| Per year | average per day × 365 |
| Life at this rate | assumed relay life / per year, counted from new |

The project does not carry product data such as the rated electrical life, so
the app assumes 100,000 switching operations per relay at rated load
(`CycleRules.relayLife`), a typical data-sheet value for KNX switch actuators
(AC1). Capacitive loads such as LED drivers wear a relay much faster. Data
sheets often count on and off together as one cycle; the app counts every
change, so the estimate errs on the cautious side. The assumption is shown in
the view, not only in its help text.

## Hints

| Hint | Condition |
| --- | --- |
| Flapping | 20 or more changes within 10 minutes (`burstCount`, `burstWindow`), with any length of history |
| Heavy wear | relay channel whose assumed life lasts less than 3 years at the observed rate (`lifeWarnYears`) |

Both are warnings and phrased as "probably": a flapping presence detector or a
logic loop, a very short follow-up time or logic that switches too often. The
project check lists the same channels under "Conspicuously many switching
cycles", computed from the telegrams of the session.
