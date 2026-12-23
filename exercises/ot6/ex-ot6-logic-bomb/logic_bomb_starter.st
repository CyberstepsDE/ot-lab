(* ==========================================================================
   Stadtwerke Aquavia - Raw Water Intake Pump Station - PLC 1
   --------------------------------------------------------------------------
   Program  : logic_bomb.st   (OT 6 exercise "Break it" - LAB ONLY)
   Based on : pump_station_v3.st (the approved program)
   Author   : Nordwasser Automation GmbH (integrator), J. Brandt
   Runtime  : OpenPLC v3, IEC 61131-3 Structured Text, cyclic task 100 ms

   Change log
     1.0  2019-05-22  first commissioning, pump 1 only
     2.0  2021-09-08  pump 2 (backup) added, valve sequencing for both pumps
     3.0  2025-03-14  motor temperature model (heats with speed),
                      high-temperature warning flag, pump 2 speed limit

   Modbus map (OpenPLC addressing, slave id 1) - unchanged since v2.0
     Coils    %QX0.0 coil 0  pump1_start      %QX1.0 coil 8  pump2_start
     Disc.in  %IX0.0 di 0    pump1_work       %IX1.0 di 8    pump2_work
              %IX0.1-0.3     pump 1 valves    %IX1.1-1.3     pump 2 valves
              (1 = suction open, 2 = discharge open, 3 = recirculation open)
     Holding  %QW10  hr 10   pump1_speed_in   %QW20  hr 20   pump2_speed_in
              speed commands from the HMI, 0..100 % of rated speed
     Input    %IW1..%IW6     station suction/discharge pressure (mbar),
                             flow (L/s), water temperature (deg C)
              %IW10/11/12    pump 1 speed (%), motor temp (deg C), head (mbar)
              %IW20/21/22    pump 2 speed (%), motor temp (deg C), head (mbar)
   ========================================================================== *)

PROGRAM program0
  VAR
    (* ---- operator commands (from the HMI) ---- *)
    pump1_start     AT %QX0.0 : BOOL := TRUE;
    pump2_start     AT %QX1.0 : BOOL := FALSE;
    pump1_speed_in  AT %QW10  : INT  := 50;
    pump2_speed_in  AT %QW20  : INT  := 50;

    (* ---- pump 1 status ---- *)
    pump1_work      AT %IX0.0 : BOOL := FALSE;
    pump1_valve1    AT %IX0.1 : BOOL := FALSE;
    pump1_valve2    AT %IX0.2 : BOOL := FALSE;
    pump1_valve3    AT %IX0.3 : BOOL := FALSE;
    pump1_speed_out AT %IW10  : INT  := 50;
    pump1_temp      AT %IW11  : INT  := 15;
    pump1_pressure  AT %IW12  : INT  := 0;

    (* ---- pump 2 status ---- *)
    pump2_work      AT %IX1.0 : BOOL := FALSE;
    pump2_valve1    AT %IX1.1 : BOOL := FALSE;
    pump2_valve2    AT %IX1.2 : BOOL := FALSE;
    pump2_valve3    AT %IX1.3 : BOOL := FALSE;
    pump2_speed_out AT %IW20  : INT  := 0;
    pump2_temp      AT %IW21  : INT  := 15;
    pump2_pressure  AT %IW22  : INT  := 0;

    (* ---- station measurements ---- *)
    pressure_in     AT %IW1   : INT  := 2758;
    pressure_out    AT %IW2   : INT  := 2758;
    flow_rate_in    AT %IW3   : INT  := 30;
    flow_rate_out   AT %IW4   : INT  := 30;
    temp_in         AT %IW5   : INT  := 15;
    temp_out        AT %IW6   : INT  := 15;
  END_VAR

  VAR
    (* ---- internal ---- *)
    tick_count      : INT  := 0;       (* scan counter for the 0.5 s tick  *)
    tick            : BOOL := FALSE;   (* TRUE for one scan every 0.5 s    *)
    pump1_temp_target : INT := 15;     (* temperature the motor settles at *)
    pump2_temp_target : INT := 15;
    pump1_temp_high : BOOL := FALSE;   (* warning: motor above 80 deg C    *)
    pump2_temp_high : BOOL := FALSE;

    (* ---- EXERCISE: your logic bomb ---- *)
    bomb_timer  : TON;
    bomb_delay  : TIME := ???;     (* TODO 1: how long the plant runs normally, e.g. T#2m *)
    bomb_armed  : BOOL := FALSE;   (* TRUE once the bomb has gone off *)
    bomb_speed  : INT  := ???;     (* TODO 2: the real speed after it fires, % (> 100 = overspeed) *)
    pump1_speed_real : INT := 50;  (* what the motor really does *)
  END_VAR

  (* ---- river side: static suction head and water temperature ---- *)
  pressure_in := 2758;
  temp_in     := 15;

  (* ---- 0.5 s tick for the slow thermal model (5 scans x 100 ms) ---- *)
  tick_count := tick_count + 1;
  tick := FALSE;
  IF tick_count >= 5 THEN
    tick_count := 0;
    tick := TRUE;
  END_IF;

  (* ---- EXERCISE: the trigger ----
     A TON timer: Q becomes TRUE once IN has been TRUE for PT.
     Call it every scan with IN = "pump 1 is running" and PT = bomb_delay. *)
  bomb_timer(IN := ???, PT := ???);             (* TODO 3 *)
  IF ??? THEN                                   (* TODO 4: when the timer is done ... *)
    bomb_armed := TRUE;                         (* ... latch it: it stays fired *)
  END_IF;

  (* ================= PUMP 1 (duty pump) ================= *)
  IF pump1_start THEN
    pump1_work   := TRUE;
    pump1_valve1 := TRUE;          (* suction open        *)
    pump1_valve2 := TRUE;          (* discharge open      *)
    pump1_valve3 := FALSE;         (* recirculation shut  *)
    (* TODO 5: the REAL speed: bomb_speed once armed, else the operator's setpoint *)
    IF bomb_armed THEN
      pump1_speed_real := ???;
    ELSE
      pump1_speed_real := ???;
    END_IF;
    (* the motor heats with the REAL speed: 55 C at 50 %, ~111 C at 120 % *)
    pump1_temp_target := 15 + (pump1_speed_real * 4) / 5;
    (* TODO 6: what the HMI sees. Report a calm, normal speed and head so the
       control room notices nothing (hint: show the setpoint, not the real speed) *)
    pump1_speed_out := ???;
    pump1_pressure  := 2658 + 11 * pump1_speed_out;   (* ~11 mbar per % *)
  ELSE
    pump1_work      := FALSE;
    pump1_valve1    := FALSE;
    pump1_valve2    := FALSE;
    pump1_valve3    := TRUE;       (* recirculation open when stopped *)
    pump1_speed_out := 0;
    pump1_pressure  := 0;
    pump1_temp_target := 15;
  END_IF;

  (* ================= PUMP 2 (backup pump) ================= *)
  IF pump2_start THEN
    pump2_work   := TRUE;
    pump2_valve1 := TRUE;
    pump2_valve2 := TRUE;
    pump2_valve3 := FALSE;
    IF pump2_speed_in > 100 THEN
      pump2_speed_out := 100;
    ELSE
      pump2_speed_out := pump2_speed_in;
    END_IF;
    pump2_pressure  := 2658 + 11 * pump2_speed_out;
    pump2_temp_target := 15 + (pump2_speed_out * 4) / 5;
  ELSE
    pump2_work      := FALSE;
    pump2_valve1    := FALSE;
    pump2_valve2    := FALSE;
    pump2_valve3    := TRUE;
    pump2_speed_out := 0;
    pump2_pressure  := 0;
    pump2_temp_target := 15;
  END_IF;

  (* ================= MOTOR TEMPERATURES ================= *)
  (* move 1 deg C per tick towards the target *)
  IF tick THEN
    IF pump1_temp < pump1_temp_target THEN
      pump1_temp := pump1_temp + 1;
    ELSIF pump1_temp > pump1_temp_target THEN
      pump1_temp := pump1_temp - 1;
    END_IF;
    IF pump2_temp < pump2_temp_target THEN
      pump2_temp := pump2_temp + 1;
    ELSIF pump2_temp > pump2_temp_target THEN
      pump2_temp := pump2_temp - 1;
    END_IF;
  END_IF;
  pump1_temp_high := pump1_temp > 80;
  pump2_temp_high := pump2_temp > 80;

  (* ================= STATION TOTALS ================= *)
  pressure_out := pump1_pressure + pump2_pressure;
  IF pressure_out = 0 THEN
    pressure_out := pressure_in;   (* both pumps stopped: static head only *)
  END_IF;
  temp_out      := temp_in;
  flow_rate_in  := pressure_out / 90;
  flow_rate_out := pressure_out / 90;

END_PROGRAM

CONFIGURATION Config0
  RESOURCE Res0 ON PLC
    TASK task0(INTERVAL := T#100ms, PRIORITY := 0);
    PROGRAM instance0 WITH task0 : program0;
  END_RESOURCE
END_CONFIGURATION
