# Base: FUXA SCADA server (Node.js). We use the pre-built image from
# github.com/zakharb/labshock which packages FUXA + Node-RED in one image.
# Our appdata overlays replace all project config and branding.
FROM zakharbz/labshock-scada:v2.0.0

# Project database — pump station dashboard, OT-Lab branding
COPY appdata/project.fuxap.db /usr/src/app/FUXA/server/_appdata/project.fuxap.db
COPY appdata/mysettings.json  /usr/src/app/FUXA/server/_appdata/mysettings.json

# Patch page title (compiled Angular bundle)
COPY appdata/index.html /usr/src/app/FUXA/client/dist/index.html

COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

ENTRYPOINT ["/entrypoint.sh"]
CMD ["docker-entrypoint.sh", "npm", "start"]
