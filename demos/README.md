# Aquavia lab — demo walkthroughs

One short walkthrough per session demo: the exact commands and a screenshot of
the result. Run each from a clean plant (`./lab reset`) unless noted.

| # | Demo | Session | File |
|---|---|---|---|
| 1 | Start the plant, open the control room (pump + reservoir screens) | OT 1 | [ot1-start-plant.md](ot1-start-plant.md) |
| 2 | Read the whole plant with no login (recon) | OT 2 | [ot2-recon.md](ot2-recon.md) |
| 3 | Asset inventory: find devices + versions | OT 2 | [ot2-inventory.md](ot2-inventory.md) |
| 4 | Stop a pump over Modbus | OT 3 | [ot3-stop-pump.md](ot3-stop-pump.md) |
| 5 | Overspeed a pump; then the interlock stops it | OT 3 | [ot3-overspeed-interlock.md](ot3-overspeed-interlock.md) |
| 6 | Modbus man-in-the-middle (insider) | OT 3 | [ot3-mitm.md](ot3-mitm.md) |
| 7 | Stuxnet-style: HMI shows normal, pump runs hot | OT 4 | [ot4-stuxnet.md](ot4-stuxnet.md) |

Screenshots live in `img/`. Capture with the plant running:
`docker exec ... ` output, or a browser grab of FUXA/OpenPLC/historian.
