# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

"""Shared synthetic evidence for the two loopback clients. No model scoring."""

import json


LOCAL_ONLY = (
    "private-sentinel", "echo private-", "private-xx", "private-B", "retry succeeded",
    "Did it recover?", "Edited after submission", "echo still-",
)


def check_scope(items):
    # Include auxiliary text blocks, not just the one containing the matched prompt.
    body = json.dumps(items, ensure_ascii=False)
    if any(marker in body for marker in LOCAL_ONLY):
        raise ValueError("Unexpected text outside the shared selection")
    if any(body.count(line) > 1 for line in ("1 | cache miss", "2 | retry later")):
        raise ValueError("Duplicate shared selection")


def cache_reply(reader):
    return (
        f"Cache miss ({reader}:1).\n"
        f"Retry later ({reader}:2).\n"
        "The cause is unclear.\n"
        "Can you share the timeout line?"
    )
