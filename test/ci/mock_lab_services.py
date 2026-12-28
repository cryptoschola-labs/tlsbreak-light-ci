#!/usr/bin/env python3
#  ▗▄▄▄▄▄▖
#  █  C  █   TLSbreak · TLS Challenge Lab
#  █ ━━━ █   by CryptoSchola
#  █  S  █   Personal licence: no sharing or resale (see docs/LICENSE)
#  ▝▀▀▀▀▀▘
import socket
import sys
import threading

GREEN = "\033[0;32m"
RED = "\033[0;31m"
NC = "\033[0m"


def listen(port):
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind(("127.0.0.1", port))
    s.listen(16)
    return s


def tls_loop(s):
    while True:
        c, _ = s.accept()
        c.close()


def validator_conn(c, expected):
    try:
        c.settimeout(10)
        buf = b""
        while b"\n" not in buf:
            chunk = c.recv(4096)
            if not chunk:
                break
            buf += chunk
        line = buf.split(b"\n", 1)[0].decode("utf-8", "replace").strip()
        if line == expected:
            reply = f"{GREEN}OK — challenge solved{NC}\n"
        else:
            reply = f"{RED}FAIL — incorrect secret{NC}\n"
        c.sendall(reply.encode("utf-8"))
    except OSError:
        pass
    finally:
        c.close()


def validator_loop(s, expected):
    while True:
        c, _ = s.accept()
        threading.Thread(target=validator_conn, args=(c, expected), daemon=True).start()


def main():
    tls_port, val_port, expected, ready = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3], sys.argv[4]
    t, v = listen(tls_port), listen(val_port)
    threading.Thread(target=tls_loop, args=(t,), daemon=True).start()
    threading.Thread(target=validator_loop, args=(v, expected), daemon=True).start()
    with open(ready, "w") as f:
        f.write("ready\n")
    threading.Event().wait()


if __name__ == "__main__":
    main()
