# ============================================================
# Stadtwerke Aquavia - PLC 1 (pump station)
# OpenPLC v3 runtime, BUILT FROM PUBLIC SOURCE (GPL-3.0).
# No third-party pre-built images. Our Aquavia ST program is
# compiled at build time and the runtime auto-starts on boot.
# ============================================================
FROM debian:trixie-20251020

ARG OPENPLC_REPO=https://github.com/thiagoralves/OpenPLC_v3.git
ARG OPENPLC_SHA=b5d41356dab4aeadca0dd7ca64ba542f870b595d

RUN apt-get update && apt-get install -y --no-install-recommends \
        git ca-certificates sqlite3 curl \
    && rm -rf /var/lib/apt/lists/*

# --- Clone OpenPLC at a pinned commit -----------------------
RUN git clone "$OPENPLC_REPO" /workdir \
    && cd /workdir && git checkout "$OPENPLC_SHA"
WORKDIR /workdir

# Speed up the build: the lab only needs Modbus TCP, so skip the
# slow OpenDNP3 compile. disable_opendnp3 is OpenPLC's own
# supported "no DNP3" path (used for the Windows build).
RUN sed -i 's/^    install_opendnp3 "\$1"/    disable_opendnp3 "$1"/' background_installer.sh

# --- Build the runtime, matiec compiler, libmodbus, snap7 ---
RUN ./install.sh docker

# DNP3 is disabled above, but compile_program.sh still hardcodes the DNP3
# link libs. Strip them so the Modbus-only runtime links cleanly (this also
# keeps runtime recompiles - e.g. ./lab scenario - working in the container).
RUN sed -i 's/ -lasiodnp3 -lasiopal -lopendnp3 -lopenpal//g' webserver/scripts/compile_program.sh

# --- Overlay our Aquavia programs and compile the default ----
COPY program/aquavia_pump.st          /workdir/webserver/st_files/aquavia_pump.st
COPY program/aquavia_pump_hardened.st /workdir/webserver/st_files/aquavia_pump_hardened.st
COPY program/aquavia_pump_stuxnet.st  /workdir/webserver/st_files/aquavia_pump_stuxnet.st
RUN cd /workdir/webserver && ./scripts/compile_program.sh aquavia_pump.st \
    && test -x ./core/openplc

# --- Seed the DB: register programs, boot in RUN mode --------
COPY seed_db.sql /tmp/seed_db.sql
RUN sqlite3 /workdir/webserver/openplc.db < /tmp/seed_db.sql \
    && echo "aquavia_pump.st" > /workdir/webserver/active_program

# --- Persistent-volume layout (as upstream's own Dockerfile) -
RUN mkdir -p /docker_persistent/st_files \
    && cp /workdir/webserver/openplc.db        /docker_persistent/openplc.db \
    && mv /workdir/webserver/openplc.db        /workdir/webserver/openplc_default.db \
    && cp /workdir/webserver/dnp3.cfg          /docker_persistent/dnp3.cfg 2>/dev/null; \
       mv /workdir/webserver/dnp3.cfg          /workdir/webserver/dnp3_default.cfg 2>/dev/null; \
       cp -r /workdir/webserver/st_files/.     /docker_persistent/st_files/ \
    && mv /workdir/webserver/st_files          /workdir/webserver/st_files_default \
    && cp /workdir/webserver/active_program    /docker_persistent/active_program \
    && mv /workdir/webserver/active_program    /workdir/webserver/active_program_default \
    && touch /docker_persistent/persistent.file /docker_persistent/mbconfig.cfg \
    && ln -sf /docker_persistent/openplc.db       /workdir/webserver/openplc.db \
    && ln -sf /docker_persistent/dnp3.cfg         /workdir/webserver/dnp3.cfg \
    && ln -sf /docker_persistent/st_files         /workdir/webserver/st_files \
    && ln -sf /docker_persistent/active_program   /workdir/webserver/active_program \
    && ln -sf /docker_persistent/persistent.file  /workdir/webserver/persistent.file \
    && ln -sf /docker_persistent/mbconfig.cfg     /workdir/webserver/mbconfig.cfg

EXPOSE 502 8080
ENTRYPOINT ["./start_openplc.sh"]
