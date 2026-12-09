# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

"""Loopback Chat Completions fixture for the pinned OpenCode smoke test."""

import argparse
from http.server import BaseHTTPRequestHandler
import json
from pathlib import Path
from socketserver import ThreadingTCPServer
import time


PROMPT = "Ask the fixture color question."
QUESTION = "Which fixture color should we use?"
TOOL_CALL_ID = "call_fixture_color"
EXPECTED_ANSWER = (
    f'User has answered your questions: "{QUESTION}"="Indigo". '
    "You can now continue with the user's answers in mind."
)


def choose_response(messages, tools):
    if "question" not in {tool["function"]["name"] for tool in tools}:
        # OpenCode starts an auxiliary title request without tools.
        return {"content": "Fixture color"}, "stop"

    message = messages[-1]
    if message["role"] == "tool":
        if (
            message.get("tool_call_id") != TOOL_CALL_ID
            or message.get("is_error")
            or message["content"] != EXPECTED_ANSWER
        ):
            raise ValueError("Expected OpenCode to submit Indigo")
        return {"content": "Moon Rabbit fixture accepted Indigo."}, "stop"

    content = message["content"]
    if isinstance(content, str):
        content = [{"type": "text", "text": content}]
    if message["role"] != "user" or not any(
        item.get("type") == "text" and item.get("text") == PROMPT for item in content
    ):
        raise ValueError("Expected the terminal smoke prompt or its answer")

    question = {
        "question": QUESTION, "header": "Fixture color", "multiple": False,
        "options": [
            {"label": "Indigo", "description": "Choose indigo."},
            {"label": "Green", "description": "Choose green."},
        ],
    }
    return {"tool_calls": [{
        "index": 0, "id": TOOL_CALL_ID, "type": "function",
        "function": {"name": "question", "arguments": json.dumps({"questions": [question]})},
    }]}, "tool_calls"


def stream_response(model, response, reason):
    chunks = (
        {"index": 0, "delta": {"role": "assistant"}, "finish_reason": None},
        {"index": 0, "delta": response, "finish_reason": None},
        {"index": 0, "delta": {}, "finish_reason": reason},
    )
    events = []
    for choice in chunks:
        event = {
            "id": "chatcmpl-fixture", "object": "chat.completion.chunk", "created": 1,
            "model": model, "choices": [choice],
        }
        events.append(f"data: {json.dumps(event)}\n\n")
    return ("".join(events) + "data: [DONE]\n\n").encode()


def wait_for_question_release(gate):
    deadline = time.monotonic() + 15
    while not gate.is_file():
        if time.monotonic() >= deadline:
            raise ValueError("The test did not release the background question")
        time.sleep(0.02)


class CompletionHandler(BaseHTTPRequestHandler):
    def do_POST(self):
        if self.path != "/v1/chat/completions":
            self.send_error(404)
            return
        if self.headers.get("Authorization") != "Bearer moon-rabbit-test":
            self.send_error(401, "A fixture token is required")
            return
        try:
            size = int(self.headers.get("Content-Length", "0"))
            if not 0 < size <= 1024 * 1024:
                raise ValueError("Missing or oversized body")
            request = json.loads(self.rfile.read(size))
            response, reason = choose_response(request["messages"], request.get("tools", []))
            if reason == "tool_calls":
                wait_for_question_release(self.server.question_gate)
            body = stream_response(request["model"], response, reason)
        except (AttributeError, IndexError, KeyError, TypeError, ValueError) as error:
            self.send_error(400, str(error))
            return
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("port_file", type=Path)
    args = parser.parse_args()
    print("Starting the OpenCode Chat Completions fixture on loopback", flush=True)
    with ThreadingTCPServer(("127.0.0.1", 0), CompletionHandler) as server:
        server.daemon_threads = True
        server.question_gate = args.port_file.parent / "workspace" / "release-question"
        args.port_file.write_text(f"{server.server_address[1]}\n", encoding="ascii")
        server.serve_forever()


if __name__ == "__main__":
    main()
