#!/usr/bin/env python3
"""
Fake Siemens S7-1200 - information-only device (OT 2 inventory).

Speaks just enough S7comm (ISO-on-TCP / TPKT + COTP + S7) to answer a
reconnaissance "Read SZL" for component identification, so nmap's
s7-info NSE, plcscan, or python-snap7 get a vendor, order number and
firmware. It does NOT control anything and accepts no writes - a decoy
/ real asset to find and map to a CVE (e.g. the S7-1200 is reachable on
the field network when it should not be).

Reported identity:
  Module      : 6ES7 212-1AE40-0XB0  (S7-1200 CPU 1212C)
  Basic FW    : V 4.2.3
  Plant id    : Aquavia Pump Station
  Serial      : S C-AQ1212C2024
Listens on TCP 102.
"""
import os, re, socket, socketserver, struct, logging

logging.basicConfig(level=logging.INFO, format="%(asctime)s s7-1200 %(message)s")
log = logging.getLogger("s7")

PORT = int(os.getenv("S7_PORT", "102"))

MODULE   = os.getenv("S7_MODULE", "6ES7 212-1AE40-0XB0 ")
HW_FW    = os.getenv("S7_HWFW",   "6ES7 212-1AE40-0XB0 ")
PLANT    = os.getenv("S7_PLANT",  "Aquavia Pump Station")
SERIAL   = os.getenv("S7_SERIAL", "S C-AQ1212C2024")
COPYRIGHT= "Original Siemens Equipment"
SYSNAME  = os.getenv("S7_SYSNAME", "S71200/ET200MP station_1")
MODNAME  = "CPU 1212C DC/DC/DC"
S7_FW    = os.getenv("S7_FW", "V 4.2.3")   # basic firmware string


def tpkt(payload: bytes) -> bytes:
    return struct.pack(">BBH", 0x03, 0x00, len(payload) + 4) + payload


def cotp_cc(src_ref: bytes, dst_ref: bytes) -> bytes:
    # COTP Connection Confirm (len, PDU type 0xD0, dst, src, class0)
    body = struct.pack(">BBHHB", 0xD0, 0x00, 0x00, 0x00, 0x00)
    # reflect refs: dst=remote src, src=our ref
    body = b"\xd0" + dst_ref + src_ref + b"\x00"
    return bytes([len(body)]) + body


def _txt(text: str, length: int) -> bytes:
    return text.encode("latin-1")[:length].ljust(length, b"\x00")


def _fw_tuple(fw: str):
    """'V 4.2.3' -> (4, 2, 3)."""
    nums = [int(n) for n in re.findall(r"\d+", fw)[:3]]
    return tuple((nums + [0, 0, 0])[:3])


def build_szl_0011() -> bytes:
    # SZL-ID 0x0011: module identification. Records are 28 bytes:
    # index(2) + order number MlfB(20) + BGTyp(2) + Ausbg(2) + Ausbe(2).
    # Index 1 = module, 6 = basic hardware, 7 = basic firmware. The firmware
    # version sits in Ausbg/Ausbe as 'V', major, minor, patch - that is what
    # nmap's s7-info and snap7 read as "Version".
    major, minor, patch = _fw_tuple(S7_FW)
    order = MODULE.strip()
    recs = [
        (0x0001, order, 0x0000, 0x0000, 0x0000),
        (0x0006, order, 0x0000, 0x0000, 0x0000),
        (0x0007, "", 0x0000, 0x5600 | major, (minor << 8) | patch),
    ]
    body = b"".join(struct.pack(">H", i) + _txt(t, 20) + struct.pack(">HHH", bg, a, b)
                    for i, t, bg, a, b in recs)
    return struct.pack(">HHHH", 0x0011, 0x0000, 28, len(recs)) + body


def build_szl_001c() -> bytes:
    # SZL-ID 0x001C: component identification. Records are 34 bytes:
    # index(2) + text(32). nmap's s7-info reads indexes 1-5 by position.
    records = [
        (0x0001, SYSNAME),    # name of the automation system
        (0x0002, MODNAME),    # name of the module
        (0x0003, PLANT),      # plant identification
        (0x0004, COPYRIGHT),
        (0x0005, SERIAL),     # serial number of the module
        (0x0007, MODULE),     # module type name (order number) - 07_inventory
        (0x000A, S7_FW),      # firmware string - 07_inventory reads "V x.y.z"
    ]
    body = b"".join(struct.pack(">H", i) + _txt(t, 32) for i, t in records)
    return struct.pack(">HHHH", 0x001C, 0x0000, 34, len(records)) + body


def s7_szl_response(pdu_ref: bytes, szl_id: int = 0x001C) -> bytes:
    szl = build_szl_0011() if szl_id == 0x0011 else build_szl_001c()
    # user data parameter (read SZL ack) + data block
    param = b"\x00\x01\x12\x08\x12\x84\x01\x01\x00\x00\x00\x00"
    data  = b"\xff\x09" + struct.pack(">H", len(szl)) + szl
    # S7 header (userdata ack): 0x32, type 0x07, redid 0, pdu ref, parlen, datalen
    s7h = struct.pack(">BBHHHH", 0x32, 0x07, 0x0000,
                      struct.unpack(">H", pdu_ref)[0], len(param), len(data))
    cotp = b"\x02\xf0\x80"
    return tpkt(cotp + s7h + param + data)


def _requested_szl(s7: bytes) -> int:
    """SZL-ID asked for in a userdata Read-SZL request (0x001C if unclear)."""
    try:
        parlen = struct.unpack(">H", s7[6:8])[0]
        data = s7[10 + parlen:]          # ff 09 00 04 <szl id> <index>
        return struct.unpack(">H", data[4:6])[0]
    except Exception:
        return 0x001C


class S7Handler(socketserver.BaseRequestHandler):
    def handle(self):
        peer = self.client_address[0]
        try:
            while True:
                hdr = self._recvn(4)
                if not hdr:
                    break
                _, _, length = struct.unpack(">BBH", hdr)
                rest = self._recvn(length - 4)
                if rest is None:
                    break
                cotp_type = rest[1] if len(rest) > 1 else 0
                if cotp_type == 0xE0:  # COTP Connection Request
                    # refs: after len(0),type(1): dst(2),src(2)
                    dst_ref = rest[2:4]; src_ref = rest[4:6]
                    self.request.sendall(tpkt(cotp_cc(src_ref, dst_ref)))
                    log.info("%s connected (COTP)", peer)
                elif cotp_type == 0xF0:  # COTP DT Data -> S7 pdu (skip 3-byte COTP DT)
                    s7 = rest[3:]
                    if len(s7) >= 2 and s7[0] == 0x32:
                        rosctr = s7[1]
                        pdu_ref = s7[4:6] if len(s7) >= 6 else b"\x00\x00"
                        if rosctr == 0x01:   # Job - setup communication
                            self.request.sendall(self._setup_ack(pdu_ref))
                        elif rosctr == 0x07: # Userdata - SZL read
                            szl_id = _requested_szl(s7)
                            self.request.sendall(s7_szl_response(pdu_ref, szl_id))
                            log.info("%s read SZL 0x%04x (identification served)", peer, szl_id)
        except (ConnectionResetError, BrokenPipeError):
            pass
        except Exception as e:
            log.warning("%s: %s", peer, e)

    def _setup_ack(self, pdu_ref: bytes) -> bytes:
        param = b"\xf0\x00\x00\x01\x00\x01\x00\xf0"  # setup comm ack, pdu size 240
        s7h = struct.pack(">BBHHHHBB", 0x32, 0x03, 0x0000,
                          struct.unpack(">H", pdu_ref)[0], len(param), 0, 0x00, 0x00)
        return tpkt(b"\x02\xf0\x80" + s7h + param)

    def _recvn(self, n):
        buf = b""
        while len(buf) < n:
            c = self.request.recv(n - len(buf))
            if not c:
                return None if not buf else buf
            buf += c
        return buf


class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True


if __name__ == "__main__":
    log.info("fake S7-1200 (%s FW %s) on :%d", MODULE.strip(), S7_FW, PORT)
    with Server(("0.0.0.0", PORT), S7Handler) as srv:
        srv.serve_forever()
