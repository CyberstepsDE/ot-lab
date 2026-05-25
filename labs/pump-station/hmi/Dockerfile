FROM zakharbz/labshock-scada:v2.0.0

COPY appdata/project.fuxap.db /usr/src/app/FUXA/server/_appdata/project.fuxap.db
COPY appdata/mysettings.json /usr/src/app/FUXA/server/_appdata/mysettings.json
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

ENTRYPOINT ["/entrypoint.sh"]
CMD ["docker-entrypoint.sh", "npm", "start"]
