# OT 6 — Catch it: detect a changed PLC program

**Goal:** prove whether PLC 1 runs the approved program, and when it does not,
show exactly what changed — then review the change to decide if it is an attack.
This is the defensive half of program tampering: change control + an informed
code review.

## 1. Hash: running vs approved

The approved program has a known SHA-256. Export what the PLC actually runs and
compare:

```bash
./lab scenario ot6-approved      # PLC 1 on the approved v3
./lab program hash
```

```
running   042a2e20b036fa41110927c99e6fdfbeea8083b22ded2c845daa2789fc59fa34  PLC1:pump_station_v3.st
approved  042a2e20b036fa41110927c99e6fdfbeea8083b22ded2c845daa2789fc59fa34  aquavia/images/ews/projects/aquavia_pumpstation/programs/pump_station_v3.st
MATCH - PLC1 runs the approved program
```

Now load the integrator update and check again:

```bash
./lab scenario ot6-integrator-update 3m
./lab program hash          # exit code 2 on mismatch
```

```
running   eb85cfbbc79a8531c7e58ba28eedcd36b7f381b2d7c527f634ae698a8723be7a  PLC1:pump_station_v4.st
approved  042a2e20b036fa41110927c99e6fdfbeea8083b22ded2c845daa2789fc59fa34  aquavia/images/ews/projects/aquavia_pumpstation/programs/pump_station_v3.st
MISMATCH - PLC1 does NOT run the approved program (./lab program diff)
```

A one-line hash told you the program changed — the same check works even for the
Stuxnet-style tamper from OT 4 and the web-upload from OT 7, which leave the
Modbus registers untouched and so pass every process check.

The OpenPLC web IDE shows which program is loaded and running
(http://localhost:8080, `openplc`/`openplc`):

![OpenPLC web IDE: the loaded program and the program list](img/ot6-openplc-ide.png)

## 2. Diff: what changed

The hash says *that* it changed; the diff says *what*:

```bash
./lab program diff
```

It prints a unified diff from the approved program to what PLC 1 runs. The
telling parts of the integrator update:

```diff
+    bearing_test_delay : TIME := T#3m;
+    bearing_test_speed : INT  := 130;   (* test point ... % of rated speed *)
...
+  bearing_timer(IN := pump1_work, PT := bearing_test_delay);
+  IF bearing_timer.Q THEN
+    bearing_test := TRUE;
+  END_IF;
+  IF pump2_speed_in = 42 THEN          (* magic-number backdoor *)
+    bearing_test := TRUE;
+  END_IF;
...
+    IF bearing_test THEN
+      pump1_speed_act := bearing_test_speed;   (* real motor -> 130 % *)
...
+    pump1_speed_out := pump1_speed_in;         (* HMI shown the SETPOINT, not reality *)
```

## 3. Review the change — is it safe?

A diff is not a verdict. Review it (by eye and with an AI assistant — see
[`../exercises/ot6/ai-review-prompt.md`](../exercises/ot6/ai-review-prompt.md)
Prompt 2). Three things make this "maintenance update" an attack:

1. **Timed overspeed** — a `TON` arms a hard-coded **130 %** (> 100 %) speed
   three minutes after start-up, dressed up as a "bearing self-test".
2. **Magic-number backdoor** — writing 42 to HR 20 arms the same overspeed on
   demand.
3. **Forged HMI feedback** — the motor runs at the real 130 % while the HMI
   registers are fed the operator's setpoint, so the control room sees 50 %.

The instructor key (`solutions/ot6/review-findings-key.md`) lives in the private
[**ot-lab-solutions**](https://github.com/CyberstepsDE/ot-lab-solutions) repo (instructors only).

## 4. Build the check yourself

Exercise [`../exercises/ot6/ex-ot6-integrity-check/check_program.sh`](../exercises/ot6/ex-ot6-integrity-check/check_program.sh)
is a starter script with gaps: export the running program, hash it, compare with
the approved hash, and diff on mismatch. Fill the gaps, then:

```bash
./lab scenario ot6-approved            && exercises/ot6/ex-ot6-integrity-check/check_program.sh   # OK
./lab scenario ot6-integrator-update 3m && exercises/ot6/ex-ot6-integrity-check/check_program.sh  # CHANGED + diff
```

Verified on the lab (arm64 / Colima): `OK` on the approved plant (exit 0),
`CHANGED` with the diff after the update (exit 2). A filled-in reference
(`solutions/ot6/check_program_solution.sh`) is in the private
[**ot-lab-solutions**](https://github.com/CyberstepsDE/ot-lab-solutions) repo (instructors only).

## 5. Fix it with AI — add the missing speed clamp

The approved v3 has an honest weakness the review in "Read it" found: pump 1 has
**no upper speed clamp**, so an overspeed write reaches the motor (that is the
OT 3 overspeed attack). Ask an AI assistant to fix it:

> This IEC 61131-3 Structured Text program runs a pump. Pump 1 copies the speed
> setpoint straight to the motor with no limit, so a value above 100 % drives an
> overspeed. Add a clamp so pump 1's commanded speed is limited to 0..100 %,
> matching how pump 2 is already limited. Change nothing else.

Save the AI's patched program to a file (e.g. `my_clamp.st`): it should replace
`pump1_speed_out := pump1_speed_in;` with a 0..100 clamp. Load **your** version
and confirm the overspeed is now refused:

```bash
./lab program load my_clamp.st "Pump Station (clamped)"
# try the overspeed attack again:
docker exec aquavia-attacker python3 -c "from pymodbus.client import ModbusTcpClient as C; c=C('10.10.1.10'); c.connect(); c.write_register(10,9999,slave=1)"
./lab status | grep process
```

Measured (arm64 / Colima): the setpoint register HR 10 still accepts 9999, but
the **actual** speed (IR 10) clamps to **100** — before the fix it followed to
9999. The pump is now protected in the PLC, where it belongs, not only at the
firewall. Verify the change is what you think with the same hash/diff:
`./lab program diff` (clamp added), then restore with `./lab scenario default`
or load the approved v3 (`./lab program approved`).

This is the defensive bookend of OT 6: you read unfamiliar logic (Read it),
saw how it is sabotaged (Break it), detected a change (Catch it), and used AI to
**fix** a real weakness — each time checking the AI against the running plant.

## The limit of a code review (bridge to OT 7)

A stealth variant of the integrator update (in the private
[**ot-lab-solutions**](https://github.com/CyberstepsDE/ot-lab-solutions) repo, instructors only) ramps the speed
up slowly (disguised as "impeller-wear flow compensation") with no magic number
and no step change, and can slip past a naive AI review. The hash/diff still
flags that the program changed, and **process monitoring** still catches the
consequence: the motor temperature the bomb cannot hide. That is OT 7.

Restore: `./lab scenario default`.
