FROM wzy318/openplc

# Copy our custom PLC program into both locations:
#   /workdir/st_files/         — for reference / restore scripts
#   /workdir/webserver/st_files/ — where the webserver (cd webserver && python2.7 webserver.py)
#                                  actually reads/writes program files at runtime
COPY programs/ /workdir/st_files/
COPY programs/ /workdir/webserver/st_files/

# Copy and enable custom entrypoint
COPY entrypoint.sh /workdir/ot_entrypoint.sh
RUN chmod +x /workdir/ot_entrypoint.sh

EXPOSE 8080 502

ENTRYPOINT ["/workdir/ot_entrypoint.sh"]
