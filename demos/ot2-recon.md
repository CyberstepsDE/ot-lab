# OT 2 — Read the whole plant with no login

**Goal:** show that Modbus has no authentication.

```bash
./lab attack 01_recon.py        # reads coils, inputs, holding regs from PLC 1
```

It prints pump status, process values and the **writable** attack surface — all
with "NO authentication required". Point out: the same registers the HMI reads,
anyone on the network can read (and write).
