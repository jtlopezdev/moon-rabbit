# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

"""Controlled PTY child: scroll below row one and echo keys in a reserved color band."""
import json
import os
from pathlib import Path
import select
import sys
import termios
import time
import tty

# Fixed-size numbered lines keep the displayed text changing throughout the run.
CHUNKS = [b"".join(f"{batch:02x}{line:02x}".encode() + b"0123456789" * 6 + b"\r\n"
                   for line in range(16)) for batch in range(256)]
INTERVAL = 0.008  # Offer about 129 KiB/s. A backpressured PTY will accept less.


def echo(key, columns):
    color = {b"b": b"0;0;255", b"r": b"255;0;0", b"g": b"0;255;0"}[key]
    # Save the scroll cursor, color row one, echo the key, then restore the cursor.
    os.write(1, b"\x1b7\x1b[H\x1b[48;2;" + color + b"m" + key + b" " * (columns - 2) + b"\x1b[0m\x1b8")


def wait_for_start():
    pulse = True
    # Keep the window producing frames until capture sees the ready band.
    while not select.select([0], [], [], 0.10)[0]:
        os.write(1, b"\x1b7\x1b[2;1H" + (b"." if pulse else b" ") + b"\x1b8")
        pulse = not pulse
    if os.read(0, 1) != b"p":
        raise RuntimeError("unexpected start key")
    os.write(1, b"\x1b7\x1b[2;1H \x1b8")


def main(result):
    startup = result.with_name("workload-startup.log")
    startup.write_text("PTY workload started\n", encoding="ascii")
    columns, rows = os.get_terminal_size(1)
    settings = termios.tcgetattr(0)
    tty.setraw(0)
    try:
        os.write(1, f"\033[2J\033[?25l\033[3;{rows}r\033[{rows};1H".encode())
        echo(b"b", columns)
        with startup.open("a", encoding="ascii") as log:
            log.write(f"Wrote ready band to the {columns} x {rows} PTY\n")
        wait_for_start()
        count = 0
        started = None
        batch = 0
        next_write = time.monotonic()
        while True:
            if select.select([0], [], [], max(0, next_write - time.monotonic()))[0]:
                key = os.read(0, 1)
                if key in (b"r", b"g"):
                    echo(key, columns)
                elif key == b"s":
                    started = time.monotonic()
                    count = 0
                elif key == b"q" and started is not None:
                    report = dict(bytes=count, seconds=time.monotonic() - started, columns=columns, rows=rows)
                    pending = result.with_suffix(".tmp")
                    pending.write_text(json.dumps(report))
                    pending.replace(result)
                    return
                elif not key:
                    raise RuntimeError("terminal closed during benchmark")
            if time.monotonic() >= next_write:
                count += os.write(1, CHUNKS[batch])
                batch = (batch + 1) % len(CHUNKS)
                next_write = time.monotonic() + INTERVAL
    finally:
        termios.tcsetattr(0, termios.TCSANOW, settings)


if __name__ == "__main__":
    main(Path(sys.argv[1]))
