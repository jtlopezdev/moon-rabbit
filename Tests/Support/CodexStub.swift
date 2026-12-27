// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// A disposable read-only Codex peer and a raw TUI on the real PTY. Neither
/// binary nor account is needed. The trace records *every* attempted RPC
/// except the WebSocket initialization handshake.
enum CodexStub {
    static let program = #"""
        from pathlib import Path
        import base64, hashlib, json, os, socket, sys, time, tty

        def record(text):
            with open("trace", "a") as out: print(text, file=out)

        def serve(q):
            kind, p = q["method"], q.get("params", {})
            if kind == "initialize":
                assert set(p["capabilities"]) == {"optOutNotificationMethods"}
                excluded = p["capabilities"]["optOutNotificationMethods"]
                assert len(excluded) == len(set(excluded)) == 88
                assert {"item/started", "item/completed", "item/agentMessage/delta",
                        "item/commandExecution/outputDelta", "turn/started", "turn/completed",
                        "thread/closed", "thread/name/updated", "account/updated"} <= set(excluded)
                return {"userAgent":"fake"}
            record(kind + " " + p.get("turnId",""))
            if kind == "thread/loaded/list":
                if Path("other").exists(): return {"data":["thread", "new"]}
                return {"data":["thread"] if Path("client").exists() else []}
            if kind == "thread/turns/list":
                assert p["threadId"] == "thread" and p["itemsView"] == "notLoaded"
                files = sorted(Path().glob("turn-*"), reverse=True)
                seq = [dict(id=f.name, status="completed", itemsView="notLoaded", items=[])
                       for f in files]
                if seq and Path("working").exists(): seq[0]["status"] = "inProgress"
            elif kind == "thread/items/list":
                n = p["turnId"]
                assert p["threadId"] == "thread"
                assert Path(n).is_file()
                while Path("pause").exists() or Path("pause-" + n).exists(): time.sleep(.01)
                text = Path(n).read_text()
                data = json.loads(Path("reply-" + n).read_text())
                for item in data:
                    if item.get("cwd") == "<work>": item["cwd"] = os.getcwd()
                block = dict(type="text", text=text)
                first = dict(type="userMessage", id="ask", content=[block])
                seq = [dict(turnId=n,item=i) for i in [first] + data]
            else:
                raise ValueError(kind)
            start = int(p.get("cursor", 0))
            end = start + p["limit"]
            return dict(data=seq[start:end], nextCursor=str(end) if len(seq)>end else None)

        def connection(sock):
            with sock.makefile("rb") as f:
                first = f.readline()
                if not first: return
                assert first.startswith(b"GET / ")
                while True:
                    line = f.readline()
                    if line == b"\r\n": break
                    if not line: return
                    if line.lower().startswith(b"sec-websocket-key: "):
                        key = line.split()[1] + b"258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
                digest = base64.b64encode(hashlib.sha1(key).digest())
                head = b"HTTP/1.1 101 OK\r\nConnection: Upgrade\r\nUpgrade: websocket\r\n"
                sock.sendall(head + b"Sec-WebSocket-Accept: " + digest + b"\r\n\r\n")
                while True:
                    frame = f.read(2)
                    if not frame: return
                    assert frame[0] == 129 and frame[1] & 128
                    size = frame[1] & 127
                    if size == 126: size = int.from_bytes(f.read(2), "big")
                    mask = f.read(4)
                    req = json.loads(bytes(x ^ mask[i%4] for i,x in enumerate(f.read(size))))
                    if req["method"] == "initialized": continue
                    if Path("wire").exists():
                        sock.sendall(bytes.fromhex(Path("wire").read_text()))
                        return
                    result = serve(req)
                    reply = dict(id=req["id"], result=result)
                    if req["method"] == "thread/turns/list" and not result["data"]:
                        detail = ("thread thread is not materialized yet; thread/turns/list "
                                  "is unavailable before first user message")
                        reply = dict(id=req["id"], error=dict(code=-32600, message=detail))
                    data = json.dumps(reply).encode()
                    n = len(data)
                    if n < 126: length = bytes([n])
                    elif n < 65536: length = b"\x7e" + n.to_bytes(2, "big")
                    else: length = b"\x7f" + n.to_bytes(8, "big")
                    sock.sendall(b"\x81" + length + data)

        def client():
            tty.setraw(0)
            log = open("bytes", "wb", buffering=0)
            os.write(1,b"\033[?2004hCodex ready\r\n")
            Path("client").touch()
            current = b""
            i = 0
            while True:
                b = os.read(0, 1)
                if not b: return
                log.write(b)
                if b == b"\x04": return
                if b == b"\r":
                    i += 1
                    n = "turn-%02d" % i
                    body = current.replace(b"\033[200~",b"").replace(b"\033[201~",b"")
                    Path("tmp").write_bytes(body)
                    Path("tmp").rename(n)
                    reply = Path("reply-" + n)
                    if reply.exists():
                        text = json.loads(reply.read_text())[-1]["text"]
                        os.write(1, text.replace("\n","\r\n").encode() + b"\r\n")
                    current = b""
                else: current += b

        if "--listen" in sys.argv:
            if Path("ignore-stop").exists():
                import signal
                signal.alarm(8)
                signal.signal(signal.SIGTERM, signal.SIG_IGN)
                os.write(1, b"private server output\r\n")
            srv = socket.socket(socket.AF_UNIX)
            srv.bind(sys.argv[sys.argv.index("--listen") + 1][7:])
            owns_tty = os.isatty(0) and os.tcgetpgrp(0) == os.getpid()
            Path("server-pid").write_text(str(os.getpid()) if owns_tty else "unattached")
            srv.listen()
            while True:
                with srv.accept()[0] as sock:
                    try: connection(sock)
                    except (ConnectionError, BrokenPipeError): pass
        else:
            client()
        """#
}
