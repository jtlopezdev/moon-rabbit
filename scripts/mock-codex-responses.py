# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

"""Loopback Responses API fixture for the real Codex CLI smoke test."""

import argparse
from http.server import BaseHTTPRequestHandler
import json
from pathlib import Path
import re
from socketserver import TCPServer


QUESTION = {
    "id": "continue_test",
    "header": "Terminal test",
    "question": "Continue the terminal test?",
    "options": [
        {"label": "Continue", "description": "Finish the test."},
        {"label": "Stop", "description": "Finish without making changes."},
    ],
}
CANCELLATION = {
    **QUESTION,
    "id": "cancel_test",
    "question": "Cancel the terminal test?",
}
QUESTIONS = {
    "Ask the fixture question.": QUESTION,
    "Ask the cancellation question.": CANCELLATION,
}


def question_item(question):
    return {
        "type": "function_call",
        "call_id": question["id"],
        "name": "request_user_input",
        "arguments": json.dumps({"questions": [question]}),
    }


def response_stream(response_id, item):
    events = [
        {"type": "response.created", "response": {"id": response_id}},
        {"type": "response.output_item.done", "item": item},
        {
            "type": "response.completed",
            "response": {
                "id": response_id,
                "usage": {"input_tokens": 0, "output_tokens": 0, "total_tokens": 0},
            },
        },
    ]
    return "".join(f"event: {event['type']}\ndata: {json.dumps(event)}\n\n" for event in events)


def contains_named_tool(tools, name):
    return any(
        tool.get("name") == name or contains_named_tool(tool.get("tools", []), name)
        for tool in tools
        if isinstance(tool, dict)
    )


def accept_answer(item):
    if item["call_id"] == CANCELLATION["id"]:
        raise ValueError("The canceled fixture question received an answer")
    expected = {"answers": {QUESTION["id"]: {"answers": ["Continue"]}}}
    if json.loads(item["output"]) != expected:
        raise ValueError("Expected the Continue option")
    return "response-answer", {
        "type": "message",
        "role": "assistant",
        "id": "fixture-accepted-answer",
        "content": [{"type": "output_text", "text": "Fixture accepted Continue."}],
    }


def response_item(tools, inputs):
    for item in reversed(inputs):
        if not isinstance(item, dict):
            continue
        if (
            item.get("type") == "function_call_output"
            and item.get("call_id") in (QUESTION["id"], CANCELLATION["id"])
        ):
            return accept_answer(item)
        if item.get("role") != "user":
            continue
        contents = item.get("content", [])
        for content in contents:
            if isinstance(content, dict) and content.get("type") == "input_text":
                prompt = content["text"].removeprefix("/plan ").strip()
                if re.sub(r"^(?:\[Image #\d+\]\s*)+", "", prompt) == "Inspect the dropped screenshot.":
                    image_count = sum(
                        entry.get("type") == "input_image"
                        and entry.get("image_url", "").startswith("data:image/png;base64,")
                        for entry in contents
                    )
                    if image_count != 2:
                        raise ValueError("Expected two PNG attachments on the user message")
                    return "response-screenshot", {
                        "type": "message",
                        "role": "assistant",
                        "id": "fixture-received-screenshot",
                        "content": [{"type": "output_text", "text": "Fixture received both screenshots."}],
                    }
                if prompt in QUESTIONS:
                    if not contains_named_tool(tools, "request_user_input"):
                        raise ValueError("The Codex request must expose the request_user_input tool")
                    question = QUESTIONS[prompt]
                    return f"response-{question['id']}", question_item(question)
    raise ValueError("Expected the terminal smoke prompt or its answer")


class ResponsesHandler(BaseHTTPRequestHandler):
    def do_POST(self):
        if self.path != "/v1/responses":
            self.send_error(404)
            return
        if self.headers.get("Authorization") != "Bearer moon-rabbit-test":
            self.send_error(401, "A fixture key is required")
            return

        try:
            size = int(self.headers.get("Content-Length", "0"))
            if not 0 < size <= 1024 * 1024:
                raise ValueError("Missing or oversized body")
            payload = json.loads(self.rfile.read(size))
            tools, inputs = payload["tools"], payload["input"]
            if not isinstance(tools, list) or not isinstance(inputs, list):
                raise ValueError("Unexpected Responses request")
        except (KeyError, TypeError, ValueError):
            self.send_error(400, "Expected a JSON Responses request")
            return

        try:
            response_id, item = response_item(tools, inputs)
        except (KeyError, TypeError, AttributeError):
            self.send_error(400, "Invalid fixture prompt or answer")
            return
        except ValueError as error:
            self.send_error(400, str(error))
            return
        stream = response_stream(response_id, item).encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Content-Length", str(len(stream)))
        self.end_headers()
        self.wfile.write(stream)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("port_file", nargs="?", type=Path)
    arguments = parser.parse_args()
    # HTTPServer performs a hostname lookup before publishing the numeric loopback port.
    with TCPServer(("127.0.0.1", 0), ResponsesHandler) as server:
        port = str(server.server_address[1])
        if arguments.port_file is not None:
            arguments.port_file.write_text(f"{port}\n", encoding="ascii")
        print(port, flush=True)
        server.serve_forever()


if __name__ == "__main__":
    main()
