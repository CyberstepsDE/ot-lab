-- Register our programs and force OpenPLC to boot straight into RUN mode.
-- This removes the old lab's "runtime not started until you press Start PLC"
-- bug: webserver.py reads Settings.Start_run_mode on boot and, when it is
-- 'true', compiles+launches the active program's compiled core by itself.

INSERT INTO Programs (Name, Description, File, Date_upload)
  SELECT 'Aquavia Pump Station', 'Raw water intake - default, no interlock', 'aquavia_pump.st', strftime('%s','now')
  WHERE NOT EXISTS (SELECT 1 FROM Programs WHERE File='aquavia_pump.st');
INSERT INTO Programs (Name, Description, File, Date_upload)
  SELECT 'Aquavia Pump Station (hardened)', 'Speed interlock + overspeed alarm', 'aquavia_pump_hardened.st', strftime('%s','now')
  WHERE NOT EXISTS (SELECT 1 FROM Programs WHERE File='aquavia_pump_hardened.st');
INSERT INTO Programs (Name, Description, File, Date_upload)
  SELECT 'Aquavia Pump Station (tampered)', 'Stuxnet-style - forges HMI values', 'aquavia_pump_stuxnet.st', strftime('%s','now')
  WHERE NOT EXISTS (SELECT 1 FROM Programs WHERE File='aquavia_pump_stuxnet.st');

UPDATE Settings SET Value='true' WHERE Key='Start_run_mode';
-- Modbus server on by default (field network); keep the default slave id 1.
UPDATE Settings SET Value='true' WHERE Key='Modbus_server';
