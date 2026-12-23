# ======================================================================
# Stadtwerke Aquavia - Zeek sensor policy (OT 7)
#
# Zeek runs in bare mode (-b) to keep RAM small, so we load only what the
# plant needs: connections, Modbus, HTTP (OpenPLC web on :8080), notices.
# All logs are JSON (one object per line) - read them with ./lab zeek.
#
# aquavia_modbus.log adds what Zeek's own modbus.log leaves out: WHICH
# register or coil each request touches and, for writes, the value(s).
# Note: these are protocol addresses, numbered from 0 (HR 10 = pump 1 speed
# setpoint, coil 0 = pump 1 start). Suricata numbers them from 1.
# ======================================================================
@load base/protocols/conn
@load base/protocols/modbus
@load base/protocols/http
@load base/frameworks/notice
@load base/frameworks/notice/weird   # weird.log: protocol oddities (e.g. a MITM rewriting bytes)
@load policy/tuning/json-logs

module Aquavia;

export {
    redef enum Log::ID += { LOG };
    redef enum Notice::Type += { Rogue_Modbus_Write, PLC_Program_Upload };

    ## hosts allowed to WRITE Modbus to the PLCs (the HMI's two NICs)
    const writers: set[addr] = { 10.10.1.5, 10.10.2.20 } &redef;

    type Info: record {
        ts:       time    &log;
        uid:      string  &log;
        src:      addr    &log;
        dst:      addr    &log;
        unit:     count   &log &optional;
        func:     string  &log;
        address:  count   &log &optional;
        quantity: count   &log &optional;
        values:   string  &log &optional;
    };
}

event zeek_init() &priority=5
    {
    Log::create_stream(Aquavia::LOG, [$columns=Info, $path="aquavia_modbus"]);
    }

function rec(c: connection, h: ModbusHeaders, func: string, a: count, q: count, v: string)
    {
    local r = Info($ts=network_time(), $uid=c$uid, $src=c$id$orig_h, $dst=c$id$resp_h,
                   $unit=h$uid, $func=func, $address=a, $quantity=q);
    if ( v != "" )
        r$values = v;
    Log::write(Aquavia::LOG, r);
    if ( /WRITE/ in func && c$id$orig_h !in writers )
        NOTICE([$note=Rogue_Modbus_Write, $conn=c,
                $msg=fmt("%s from %s (not the HMI) -> %s address %d value(s) %s",
                         func, c$id$orig_h, c$id$resp_h, a, v),
                $identifier=cat(c$id$orig_h, func, a), $suppress_for=10sec]);
    }

event modbus_read_coils_request(c: connection, headers: ModbusHeaders, start_address: count, quantity: count)
    { rec(c, headers, "READ_COILS", start_address, quantity, ""); }
event modbus_read_discrete_inputs_request(c: connection, headers: ModbusHeaders, start_address: count, quantity: count)
    { rec(c, headers, "READ_DISCRETE_INPUTS", start_address, quantity, ""); }
event modbus_read_holding_registers_request(c: connection, headers: ModbusHeaders, start_address: count, quantity: count)
    { rec(c, headers, "READ_HOLDING_REGISTERS", start_address, quantity, ""); }
event modbus_read_input_registers_request(c: connection, headers: ModbusHeaders, start_address: count, quantity: count)
    { rec(c, headers, "READ_INPUT_REGISTERS", start_address, quantity, ""); }
event modbus_write_single_coil_request(c: connection, headers: ModbusHeaders, address: count, value: bool)
    { rec(c, headers, "WRITE_SINGLE_COIL", address, 1, value ? "1" : "0"); }
event modbus_write_single_register_request(c: connection, headers: ModbusHeaders, address: count, value: count)
    { rec(c, headers, "WRITE_SINGLE_REGISTER", address, 1, cat(value)); }
event modbus_write_multiple_coils_request(c: connection, headers: ModbusHeaders, start_address: count, coils: ModbusCoils)
    {
    local v = "";
    for ( i in coils ) v += (|v| > 0 ? "," : "") + (coils[i] ? "1" : "0");
    rec(c, headers, "WRITE_MULTIPLE_COILS", start_address, |coils|, v);
    }
event modbus_write_multiple_registers_request(c: connection, headers: ModbusHeaders, start_address: count, registers: ModbusRegisters)
    {
    local v = "";
    for ( i in registers ) v += (|v| > 0 ? "," : "") + cat(registers[i]);
    rec(c, headers, "WRITE_MULTIPLE_REGISTERS", start_address, |registers|, v);
    }

# OpenPLC web: a program upload is a POST to /upload-program (then
# /upload-program-action, /compile-program, /start_plc).
event http_request(c: connection, method: string, original_URI: string, unescaped_URI: string, version: string)
    {
    if ( c$id$resp_p == 8080/tcp && method == "POST" && original_URI == "/upload-program" )
        NOTICE([$note=PLC_Program_Upload, $conn=c,
                $msg=fmt("PLC program upload to %s from %s", c$id$resp_h, c$id$orig_h)]);
    }
