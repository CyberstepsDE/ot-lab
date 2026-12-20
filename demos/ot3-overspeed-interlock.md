# OT 3 — Overspeed a pump, then stop it with an interlock

**Attack (default plant, no interlock):**

```bash
./lab attack 03_overspeed.py --pump 1 --speed 9999
```

The HMI pump-1 speed pegs at 100 % and discharge pressure goes wild — the pump
obeys a 9999 setpoint because nothing limits it.

![overspeed on HMI](img/ot3-overspeed-hmi.jpg)

**Defence — add the interlock in the PLC:**

```bash
./lab scenario ot3-hardened      # loads the interlock program + segmented firewall
./lab attack 03_overspeed.py --pump 1 --speed 9999
```

Now the actual speed is clamped to ≤60 % and an overspeed alarm is raised — the
same attack no longer reaches the motor. Restore with `./lab scenario default`.
