# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

"""Loopback HTTP and event streams for the CLI smoke fixtures."""

import argparse
from http.server import BaseHTTPRequestHandler
import json
from pathlib import Path
from socketserver import ThreadingTCPServer
import time


def wait_for_question_release(gate, timeout=15):
    deadline = time.monotonic() + timeout
    while not gate.is_file():
        if time.monotonic() >= deadline:
            raise ValueError("The test did not release the background question")
        time.sleep(0.02)


def event_stream(events):
    return "".join(f"event: {event['type']}\ndata: {json.dumps(event)}\n\n" for event in events)


class FixtureHandler(BaseHTTPRequestHandler):
    def read_payload(self):
        size = int(self.headers.get("Content-Length", "0"))
        if not 0 < size <= 1024 * 1024:
            raise ValueError("Missing or oversized body")
        return json.loads(self.rfile.read(size))

    def begin_stream(self, body):
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()


class QuestionHandler(FixtureHandler):
    """Claude and OpenCode wait for a gate before sending the first byte."""

    def do_POST(self):
        if not self.accepts(self.path):
            self.send_error(404)
            return
        if self.headers.get("Authorization") != "Bearer moon-rabbit-test":
            self.send_error(401, "A fixture token is required")
            return
        try:
            body = self.response_body(self.read_payload())
        except (AttributeError, IndexError, KeyError, TypeError, ValueError) as error:
            self.send_error(400, str(error))
            return
        self.begin_stream(body)
        self.wfile.write(body)

    @classmethod
    def serve(cls, name, description):
        parser = argparse.ArgumentParser(description=description)
        parser.add_argument("port_file", type=Path)
        args = parser.parse_args()
        print(f"Starting the {name} fixture on loopback", flush=True)
        # HTTPServer would perform a hostname lookup before publishing the numeric port.
        with ThreadingTCPServer(("127.0.0.1", 0), cls) as server:
            server.daemon_threads = True
            server.question_gate = args.port_file.parent / "workspace" / "release-question"
            args.port_file.write_text(f"{server.server_address[1]}\n", encoding="ascii")
            server.serve_forever()
