.PHONY: up down build attack logs status clean ps plc-logs test

# ── Start the lab ─────────────────────────────────────────────
up:
	docker compose up --build -d
	@echo ""
	@echo "  Lab starting... allow ~3 min for OpenPLC to compile."
	@echo ""
	@echo "  OpenPLC Web IDE : http://localhost:8080  (openplc / openplc)"
	@echo "  FUXA SCADA      : http://localhost:1881"
	@echo "  Modbus TCP      : localhost:5020  (→ plc:502)"
	@echo "  S7comm          : localhost:10102 (→ conpot:102)"
	@echo "  OPC-UA          : opc.tcp://localhost:4840"
	@echo ""
	@echo "  Enter attacker: make attack"

# ── Stop everything ───────────────────────────────────────────
down:
	docker compose down

# ── Rebuild images without cache ──────────────────────────────
build:
	docker compose build --no-cache

# ── Enter attacker shell ──────────────────────────────────────
attack:
	docker exec -it ot-attacker bash

# ── Live logs ─────────────────────────────────────────────────
logs:
	docker compose logs -f

plc-logs:
	docker compose logs -f openplc

# ── Status overview ───────────────────────────────────────────
ps:
	docker compose ps

status: ps
	@echo ""
	@docker exec ot-attacker python3 scripts/00_scan.py 2>/dev/null || \
	  echo "  (attacker container not ready yet)"

# ── Quick smoke test ──────────────────────────────────────────
test:
	@echo "[TEST] Modbus TCP (OpenPLC)..."
	@docker exec ot-attacker python3 -c "\
from pymodbus.client import ModbusTcpClient; \
c = ModbusTcpClient('192.168.10.10', port=502); \
c.connect(); \
r = c.read_holding_registers(0,10,slave=1); \
print('  PASS — registers:', r.registers) if not r.isError() else print('  FAIL'); \
c.close()" 2>/dev/null || echo "  SKIP (not ready)"

	@echo "[TEST] OPC-UA (RTU)..."
	@docker exec ot-attacker python3 -c "\
import asyncio; \
from asyncua import Client; \
async def t(): \
  async with Client('opc.tcp://192.168.10.30:4840/ot-lab/rtu/') as c: \
    ep = await c.get_endpoints(); \
    print('  PASS — endpoints:', len(ep)); \
asyncio.run(t())" 2>/dev/null || echo "  SKIP (not ready)"

	@echo "[TEST] Conpot S7comm..."
	@docker exec ot-attacker python3 -c "\
import snap7; \
c = snap7.Client(); \
c.connect('192.168.10.20', 0, 1, 102); \
print('  PASS — connected'); \
c.disconnect()" 2>/dev/null || echo "  SKIP (not ready or snap7 unavailable)"

# ── Full reset ────────────────────────────────────────────────
clean:
	docker compose down -v --remove-orphans
	docker image rm -f ot-lab-openplc ot-lab-rtu ot-lab-simulator ot-lab-attacker 2>/dev/null || true
	@echo "  Cleaned. Run 'make up' to rebuild."
