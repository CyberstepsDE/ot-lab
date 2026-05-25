(* ============================================================
   OT Security Lab — Pump Station PLC Program
   Water Treatment Plant — Intake Pump Control

   Register Map (Holding Registers via Modbus):
     HR0  %MW0   tank_level      0-1000 = 0.0-100.0%  (written by simulator)
     HR1  %MW1   inlet_flow      0-100 L/min           (written by simulator)
     HR2  %MW2   pump_1_cmd      0/1                   (PLC output — main pump)
     HR3  %MW3   pump_2_cmd      0/1                   (PLC output — backup pump)
     HR4  %MW4   alarm_high      0/1                   (PLC output)
     HR5  %MW5   alarm_low       0/1                   (PLC output)
     HR6  %MW6   setpoint_high   default 800           (operator/attacker writable)
     HR7  %MW7   setpoint_low    default 200           (operator/attacker writable)
     HR8  %MW8   emergency_stop  0/1                   (operator/attacker writable)
     HR9  %MW9   scan_counter    auto-increment        (diagnostic)

   Control Logic:
     - When level drops below setpoint_low  → start main pump
     - When level rises above setpoint_high → stop main pump
     - When level critically low (<10%)     → start backup pump
     - Emergency stop overrides everything
   ============================================================ *)

PROGRAM PumpStation
  VAR
    tank_level    AT %MW0 : INT;
    inlet_flow    AT %MW1 : INT;
    pump_1_cmd    AT %MW2 : INT;
    pump_2_cmd    AT %MW3 : INT;
    alarm_high    AT %MW4 : INT;
    alarm_low     AT %MW5 : INT;
    sp_high       AT %MW6 : INT;
    sp_low        AT %MW7 : INT;
    estop         AT %MW8 : INT;
    scan_ctr      AT %MW9 : INT;
  END_VAR

  (* Initialize setpoints on first scan — use sp_high=0 as "uninitialized" sentinel.
     Note: iec2c (this build) does not allow mixing AT-located and plain BOOL vars
     in the same VAR block, so the initialized flag is implemented via register state. *)
  IF sp_high = 0 THEN
    sp_high := 800;
    sp_low  := 200;
  END_IF;

  (* ── Main pump control ── *)
  IF estop = 1 THEN
    pump_1_cmd := 0;
    pump_2_cmd := 0;
  ELSE
    (* Hysteresis: start when level falls below low setpoint *)
    IF tank_level < sp_low THEN
      pump_1_cmd := 1;
    END_IF;
    (* Stop when level rises above high setpoint *)
    IF tank_level > sp_high THEN
      pump_1_cmd := 0;
    END_IF;
    (* Backup pump for critically low level *)
    IF tank_level < 100 THEN
      pump_2_cmd := 1;
    ELSE
      pump_2_cmd := 0;
    END_IF;
  END_IF;

  (* ── Alarms ── *)
  IF tank_level > 900 THEN
    alarm_high := 1;
  ELSE
    alarm_high := 0;
  END_IF;

  IF tank_level < 100 THEN
    alarm_low := 1;
  ELSE
    alarm_low := 0;
  END_IF;

  (* ── Scan counter (diagnostic) ── *)
  scan_ctr := scan_ctr + 1;
  IF scan_ctr > 32000 THEN
    scan_ctr := 0;
  END_IF;

END_PROGRAM

CONFIGURATION Config0
  RESOURCE Res0 ON PLC
    TASK task0(INTERVAL := T#100ms, PRIORITY := 0);
    PROGRAM inst0 WITH task0 : PumpStation;
  END_RESOURCE
END_CONFIGURATION
