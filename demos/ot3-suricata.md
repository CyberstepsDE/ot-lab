# OT 3 — Catch the rogue write with Suricata

**Goal:** detect a Modbus write that does not come from the HMI — the defensive
half of the attack demos.

> **Status (2026-12-20):** the Suricata/Zeek monitoring overlay is documented in
> `overlays/ids/` but is **not yet wired into `./lab`**. `./lab scenario
> ot7-monitor` currently only points at that overlay. Treat this page as the
> intended OT 3/OT 7 defence demo; it will be filled in with exact commands and a
> screenshot once the overlay lands. **Deck note:** this slide has no runnable
> demo yet — present the detection idea, or move the live Suricata demo to OT 7.

Idea: Suricata watches the field network and alerts on Modbus writes (FC5/FC6/
FC16) whose source is not the HMI (10.10.1.5). Re-run the OT 3 attacks
(`02_stop_pumps.py`, `03_overspeed.py`, `05_mitm.py`) and show the alert for each
unauthorized write. Reference rules live in the `ot-lab-solutions` repo.
