# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

"""Loopback Chat Completions fixture for the pinned OpenCode smoke test."""

import json

from agent_fixture import QuestionHandler, wait_for_question_release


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


class CompletionHandler(QuestionHandler):
    def accepts(self, path):
        return path == "/v1/chat/completions"

    def response_body(self, request):
        response, reason = choose_response(request["messages"], request.get("tools", []))
        if reason == "tool_calls":
            wait_for_question_release(self.server.question_gate)
        return stream_response(request["model"], response, reason)


if __name__ == "__main__":
    CompletionHandler.serve("OpenCode Chat Completions", __doc__)
