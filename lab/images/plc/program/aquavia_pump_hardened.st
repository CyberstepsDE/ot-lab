(* ============================================================
   Stadtwerke Aquavia - Raw Water Intake Pump Station
   PLC 1  (OpenPLC v3, Structured Text, IEC 61131-3)

   Fictional water utility. Two intake pumps lift raw water from
   the river into the treatment line. This is the HARDENED program (ot3-hardened):
   a speed interlock clamps pump speed to a safe maximum and
   raises an alarm, so overspeed writes no longer reach the motor.

   ---------------------------------------------------------------
   MODBUS REGISTER MAP (OpenPLC addressing)

   Coils            (FC1/5, read/write) - operator commands
     %QX0.0  coil 0   pump1_start        1 = run pump 1
     %QX1.0  coil 8   pump2_start        1 = run pump 2

   Discrete inputs  (FC2, read only)    - plant status
     %IX0.0  di 0     pump1_work         1 = pump 1 running
     %IX0.1  di 1     pump1_valve_suction
     %IX0.2  di 2     pump1_valve_discharge
     %IX0.3  di 3     pump1_valve_recirc
     %IX1.0  di 8     pump2_work
     %IX1.1  di 9     pump2_valve_suction
     %IX1.2  di 10    pump2_valve_discharge
     %IX1.3  di 11    pump2_valve_recirc

   Holding regs     (FC3/6/16, r/w)     - operator setpoints
     %QW10   hr 10    pump1_speed_in     speed command 0..100 %
     %QW20   hr 20    pump2_speed_in     speed command 0..100 %

   Input regs       (FC4, read only)    - sensors
     %IW1    ir 1     pressure_suction   mbar
     %IW2    ir 2     pressure_discharge mbar
     %IW3    ir 3     flow_suction       L/s
     %IW4    ir 4     flow_discharge     L/s
     %IW5    ir 5     temp_suction       deg C
     %IW6    ir 6     temp_discharge     deg C
     %IW10   ir 10    pump1_speed_out    actual speed %
     %IW11   ir 11    pump1_temp         motor temp deg C
     %IW12   ir 12    pump1_pressure     pump 1 head mbar
     %IW20   ir 20    pump2_speed_out    actual speed %
     %IW21   ir 21    pump2_temp         motor temp deg C
     %IW22   ir 22    pump2_pressure     pump 2 head mbar

   NOTE on security (teaching point): every coil and holding
   register above is writable over Modbus TCP with NO login.
   An attacker on the field network can stop a pump (coil 0),
   or drive pump1_speed_in to 9999 (overspeed) - the pump obeys.
   ============================================================ *)

PROGRAM program0
  VAR
    pump1_start     AT %QX0.0 : BOOL := TRUE;
    pump1_work      AT %IX0.0 : BOOL := FALSE;
    pump1_speed_in  AT %QW10  : INT  := 50;
    pump1_speed_out AT %IW10  : INT  := 50;
    pump1_temp      AT %IW11  : INT  := 0;
    pump1_pressure  AT %IW12  : INT  := 0;
    pump1_valve1    AT %IX0.1 : BOOL := FALSE;
    pump1_valve2    AT %IX0.2 : BOOL := FALSE;
    pump1_valve3    AT %IX0.3 : BOOL := FALSE;
    pump1_overspeed AT %IX0.4 : BOOL := FALSE;
    pump2_start     AT %QX1.0 : BOOL := FALSE;
    pump2_work      AT %IX1.0 : BOOL := FALSE;
    pump2_speed_in  AT %QW20  : INT  := 50;
    pump2_speed_out AT %IW20  : INT  := 50;
    pump2_temp      AT %IW21  : INT  := 0;
    pump2_pressure  AT %IW22  : INT  := 0;
    pump2_valve1    AT %IX1.1 : BOOL := FALSE;
    pump2_valve2    AT %IX1.2 : BOOL := FALSE;
    pump2_valve3    AT %IX1.3 : BOOL := FALSE;
    pump2_overspeed AT %IX1.4 : BOOL := FALSE;
    pressure_in     AT %IW1   : INT  := 2758;
    pressure_out    AT %IW2   : INT  := 6205;
    flow_rate_in    AT %IW3   : INT  := 4;
    flow_rate_out   AT %IW4   : INT  := 4;
    temp_in         AT %IW5   : INT  := 15;
    temp_out        AT %IW6   : INT  := 15;
  END_VAR

  (* ---- Baseline process values (river side, steady) ---- *)
  pressure_in := 2758;
  temp_in     := 15;

  (* ============ PUMP 1 ============ *)
  IF pump1_start THEN
    pump1_work   := TRUE;
    pump1_valve1 := TRUE;   (* suction open   *)
    pump1_valve2 := TRUE;   (* discharge open *)
    pump1_valve3 := FALSE;  (* recirc closed  *)

    (* SAFETY INTERLOCK: clamp actual speed to 60 %. An overspeed
       write to pump1_speed_in no longer reaches the motor; the
       alarm flags that someone tried. *)
    IF pump1_speed_in > 60 THEN
      pump1_speed_out := 60;
      pump1_overspeed := TRUE;
    ELSE
      pump1_speed_out := pump1_speed_in;
      pump1_overspeed := FALSE;
    END_IF;

    (* discharge head rises with speed; ~11 mbar per % speed *)
    pump1_pressure := 2658 + 11 * pump1_speed_out;

    (* motor heats while running, levels around 55 C *)
    IF pump1_temp < 55 THEN
      pump1_temp := pump1_temp + 1;
    END_IF;
  ELSE
    pump1_work      := FALSE;
    pump1_valve1    := FALSE;
    pump1_valve2    := FALSE;
    pump1_valve3    := TRUE;   (* recirc open when stopped *)
    pump1_speed_out := 0;
    pump1_pressure  := 0;
    pump1_overspeed := FALSE;
    IF pump1_temp > 15 THEN
      pump1_temp := pump1_temp - 1;
    END_IF;
  END_IF;

  (* ============ PUMP 2 (backup) ============ *)
  IF pump2_start THEN
    pump2_work   := TRUE;
    pump2_valve1 := TRUE;
    pump2_valve2 := TRUE;
    pump2_valve3 := FALSE;
    IF pump2_speed_in > 60 THEN
      pump2_speed_out := 60;
      pump2_overspeed := TRUE;
    ELSE
      pump2_speed_out := pump2_speed_in;
      pump2_overspeed := FALSE;
    END_IF;
    pump2_pressure  := 2658 + 11 * pump2_speed_out;
    IF pump2_temp < 55 THEN
      pump2_temp := pump2_temp + 1;
    END_IF;
  ELSE
    pump2_work      := FALSE;
    pump2_valve1    := FALSE;
    pump2_valve2    := FALSE;
    pump2_valve3    := TRUE;
    pump2_speed_out := 0;
    pump2_pressure  := 0;
    pump2_overspeed := FALSE;
    IF pump2_temp > 15 THEN
      pump2_temp := pump2_temp - 1;
    END_IF;
  END_IF;

  (* ---- Combined station discharge ---- *)
  pressure_out := pump1_pressure + pump2_pressure;
  IF pressure_out = 0 THEN
    pressure_out := pressure_in;   (* static head, both stopped *)
  END_IF;
  temp_out := temp_in;

  (* ---- Flows derived from head (simple hydraulics) ---- *)
  flow_rate_in  := pressure_out / 90;
  flow_rate_out := pressure_out / 90;

END_PROGRAM

CONFIGURATION Config0
  RESOURCE Res0 ON PLC
    TASK task0(INTERVAL := T#100ms, PRIORITY := 0);
    PROGRAM instance0 WITH task0 : program0;
  END_RESOURCE
END_CONFIGURATION
