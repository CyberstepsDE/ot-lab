# OT-Lab — Stadtwerke Aquavia

A realistic **water-utility OT lab** you run on one laptop with one command, for
the Cybersteps OT security weeks (Module 4). Built entirely from open-source
parts — OpenPLC v3 (GPL-3.0, from source), FUXA (MIT, from source) and our own
Python — with **no third-party pre-packaged images**.

```bash
./lab start      # run the whole plant
./lab status     # health, ports, and what's wrong if something is down
./lab selftest   # verify every scenario
```

Full documentation: **[`aquavia/README.md`](aquavia/README.md)**.

- Control room (FUXA): http://localhost:1881
- OpenPLC web IDE (PLC 1): http://localhost:8080 (`openplc`/`openplc`)
- Historian: http://localhost:8086

The plant follows the Purdue model (IT / DMZ / Control / Field) with a firewall
you harden, two PLCs (OpenPLC pump + Python reservoir/chlorine), info-only
devices with real vendor/firmware banners for the inventory exercise, a
historian, an engineering workstation, and an attacker container with the attack
scripts. See `aquavia/` for everything.

> Authorized, defensive training only. Fictional plant, isolated sandbox.

---

## Repo layout

| Path | What |
|---|---|
| `aquavia/` | **The lab.** compose, `lab.sh`, images, scenarios, attacker scripts. |
| `lab` | launcher → `aquavia/lab.sh` |
| `demos/` | per-session demo walkthroughs with commands + screenshots |
| `labs/`, `legacy/`, `attacker/`, `overlays/` | **Deprecated** — the old LabShock-based lab, kept for reference only, to be removed before the public repo is published. Do not build these. |

Reference solutions (filled scripts, Suricata rules, hardened configs) live in the
separate **private** repo `CyberstepsDE/ot-lab-solutions`, not here.
