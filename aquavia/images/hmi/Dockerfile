# ============================================================
# Stadtwerke Aquavia - HMI (FUXA SCADA, MIT).
# Built FROM FUXA's own source image (otlab/hmi:base, produced by
# `docker build` on the frangoteam/FUXA v1.3.6 Dockerfile) - no
# third-party repackaged images. We overlay the Aquavia project.
# ============================================================
FROM otlab/hmi:base

# Aquavia control-room project: views, the pump-station Modbus device
# (repointed to the field network 10.10.1.10:502), settings.
COPY appdata/project.fuxap.db /usr/src/app/FUXA/server/_appdata/project.fuxap.db
COPY appdata/mysettings.json  /usr/src/app/FUXA/server/_appdata/mysettings.json

EXPOSE 1881
