FROM zakharbz/labshock-plc:v1.1.1

COPY appdata/st_files /workdir/webserver/st_files
COPY appdata/openplc.db /workdir/webserver/openplc.db
COPY appdata/active_program /workdir/webserver/active_program
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

ENTRYPOINT ["/entrypoint.sh"]
CMD ["./start_openplc.sh"]
