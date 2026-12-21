# OT-Lab — Stadtwerke Aquavia

A realistic **water-utility OT lab** you run on one laptop with one command, for
the Cybersteps OT security weeks (Module 4). Built entirely from open-source
parts — OpenPLC v3 (GPL-3.0, from source), FUXA (MIT, from source) and our own
Python — with **no third-party pre-packaged images**. Our own images are built
from this repo and published to GHCR (`ghcr.io/cyberstepsde/ot-lab/*`, public,
linux/amd64); `./lab build` builds them all from source instead.

```bash
git clone https://github.com/CyberstepsDE/ot-lab.git && cd ot-lab
./lab start      # first run pulls the prebuilt images (~0.8 GB download), then runs the plant
./lab status     # health, ports, and what's wrong if something is down
./lab selftest   # verify every scenario
```

Full documentation: **[`aquavia/README.md`](aquavia/README.md)**.

- Control room (FUXA): http://localhost:1881
- OpenPLC web IDE (PLC 1): http://localhost:8080 (`openplc`/`openplc`)
- Historian: http://localhost:8086

## Demos

Per-session walkthroughs (commands, expected output, screenshots) live in
**[`demos/`](demos/)** — one doc per course demo; the deck slides link to them.

## Resource use

The whole plant is ~360 MiB RAM idle. Colima needs only **4 GB** — do **not**
raise it to 10 GB on a 16 GB Mac (`colima start --cpu 4 --memory 4`).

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

Reference solutions (filled scripts, Suricata rules, hardened configs) live in the
separate **private** repo `CyberstepsDE/ot-lab-solutions`, not here.
