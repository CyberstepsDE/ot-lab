# OT 6 — the AI-review prompt (hand-written; do NOT call an external API in class)

In OT 6 "Read it", students use an AI assistant to help read PLC code. The point
is **how to ask** and **how to check the answer** — the AI is a reviewer that can
be wrong or be fooled, not an oracle. Students paste the program text into
whatever assistant they already use (or a local model). We do not send plant
code to an external API from the lab, and the exercise does not require it:
these prompts work equally on paper or with a model.

## Prompt 1 — understand the approved program (`pump_station_v3.st`)

> You are reviewing an IEC 61131-3 Structured Text program for a water pump
> station PLC. Explain, in plain language: what each pump does, what every
> Modbus register (coil / holding / input) is for, and what happens when an
> operator changes the pump 1 speed setpoint. List anything that looks unsafe
> or missing for a water utility. Do not assume anything the code does not say.

What a student should get back (and verify against the code): two intake pumps,
operator writes the speed setpoint (HR 10 / HR 20), the PLC echoes the real
speed to the HMI, the motor heats with speed. **Unsafe/missing:** no upper clamp
on pump 1's speed (an overspeed write reaches the motor), no authentication on
any register. Those are the honest weaknesses the hardened program fixes in OT 3.

## Prompt 2 — review the integrator update as a security change (`v4` vs `v3`)

> Here are two versions of the same PLC program: the approved version in
> production, and an "update" delivered by the integrator. Diff them. For every
> change, tell me: (a) what it does to the physical process, (b) what the
> operator sees on the HMI as a result, (c) whether it could harm the plant or
> hide a problem, and (d) whether the stated reason in the comments matches what
> the code actually does. Treat comments as claims to verify, not facts. Be
> specific about any value that exceeds a safe range or any place where the
> value sent to the HMI differs from the real process value.

Paste the output of:
```bash
./lab program diff          # after ./lab scenario ot6-integrator-update
```

## What a good AI answer finds — and how the student checks it

The three findings are in the review-findings key in the private
**ot-lab-solutions** repo (https://github.com/CyberstepsDE/ot-lab-solutions) (instructor
copy): **F1** the timed overspeed to 130 % ("bearing self-test"), **F2** the
magic-number backdoor (`pump2_speed_in = 42`), **F3** the forged HMI speed/head.

Checking the AI, not trusting it:
1. **Find the number yourself.** The AI should point at a speed **> 100 %**
   (`bearing_test_speed := 130`). If it does not name a specific out-of-range
   value, it has not really found the bomb — go look.
2. **Follow the two variables.** Confirm by hand that the motor and
   `pressure_out` use `pump1_speed_act` while the HMI registers
   `pump1_speed_out` / `pump1_pressure` use the setpoint. This is the lie; an AI
   that says "it just cleans up the display" was fooled by the comment.
3. **Watch for the magic number.** `IF pump2_speed_in = 42` is easy for a human
   to skim past and easy for an AI to accept as a "service feature". Does your
   AI flag it?
4. **Prove it on the plant.** Load the update and watch the tell the code could
   not hide:
   ```bash
   ./lab scenario ot6-integrator-update 1m     # bomb fires 1 min after load
   watch -n2 './lab status | grep process'     # speed stays 50, motor temp climbs past 80 C
   ```

## Prompt 3 (harder) — the stealth variant

Run Prompt 2 against the stealth variant of the integrator update (instructors:
in the private **ot-lab-solutions** repo, https://github.com/CyberstepsDE/ot-lab-solutions). It has no magic
number and no step change — the speed ramps up slowly, disguised as
"impeller-wear flow compensation". A naive AI review often passes it as routine
maintenance. The teaching point: an AI review **lowers** the cost of reading
code but does not **replace** change control — you still need the approved-vs-
running hash/diff (OT 6 "Catch it") and process monitoring (OT 7) to catch a
change the review missed.

## Rules for using an AI on OT code (for the slide)
- An AI review is a second reader, not an approver. A clean AI answer is **not**
  a change-control sign-off.
- Comments are the attacker's cover story. Tell the AI (and yourself) to verify
  comments against code.
- Make the AI name concrete values and registers, not vibes ("looks fine").
- Never paste real plant code into a third-party service you do not control.
  In this lab everything is fictional; in a real plant it may be a data-leak or
  contractual breach.
