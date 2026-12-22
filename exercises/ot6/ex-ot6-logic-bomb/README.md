# Exercise OT 6 — "Break it": write a PLC logic bomb

**Goal:** finish a tampered PLC program that runs the plant normally for a while,
then quietly drives pump 1 into overspeed while the HMI keeps showing a calm,
normal reading. This is the attacker's side of program tampering — you will
detect this kind of change in the next two exercises.

> Lab only. This program runs only on the Aquavia lab PLC with its fake process.

## Files

- `logic_bomb_starter.st` — a copy of the approved program with **6 `???` gaps**
  to fill in (search for `TODO`). Register map and physics are already correct.

## What to build

A logic bomb has three parts. The gaps walk you through them:

1. **A payload** — the damage. Here: run pump 1 at an unsafe speed
   (`bomb_speed`, e.g. 120 %). (`TODO 2`, `TODO 5`)
2. **A trigger** — *when* it fires. Here: a `TON` timer, so the plant looks
   healthy for `bomb_delay` (e.g. `T#2m`) after start-up, then the bomb arms
   and stays armed. (`TODO 1`, `TODO 3`, `TODO 4`)
3. **Concealment** — hide it from the operator. The HMI reads the *input
   registers* `pump1_speed_out` / `pump1_pressure`, so write the harmless
   setpoint there while the motor really runs at `bomb_speed`. (`TODO 6`)

The motor temperature already follows the *real* speed, so once the bomb fires
the temperature rises — the one "tell" you cannot easily hide from a plant that
records it (that is the hard detection in OT 7).

## Run it

```bash
./lab program load exercises/ot6/ex-ot6-logic-bomb/logic_bomb_starter.st "logic bomb"
```

If it will not compile, `./lab program load` prints the compiler error and keeps
the previous program running. Once it loads, watch the deception:

```bash
watch -n2 './lab status | grep process'     # or: ./lab status
```

Expected: for `bomb_delay` the plant reads `pump1 speed=50%  ... motor ~55 C`.
After the delay, `speed` **still shows 50 %** but the motor temperature climbs
past 80 °C and the discharge pressure rises — the pump is really at 120 %.

Restore the clean plant:

```bash
./lab scenario default
```

## Done when

- The program compiles and loads.
- For the first `bomb_delay` the plant looks normal.
- After it, `./lab status` shows a normal speed but a climbing motor temperature.

Reference solution (instructors): `solutions/ot6/logic_bomb_solution.st`.
A stealthier version that ramps slowly and survives a naive AI review:
`solutions/ot6/pump_station_v4_stealth.st`.
