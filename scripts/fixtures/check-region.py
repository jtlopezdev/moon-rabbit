# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

"""Run one voluntary offline task in the dedicated accessibility test app."""

import argparse
import json
import os
from pathlib import Path
import plistlib
from shlex import quote
import subprocess
import tempfile
import uuid


def accessibility_app(app):
    with (app / "Contents/Info.plist").open("rb") as info:
        fields = plistlib.load(info)
    if fields["CFBundleIdentifier"] != "local.moonrabbit.accessibility":
        raise ValueError("Use a local build of Moon Rabbit Accessibility.app")
    return app / "Contents/MacOS/Moon Rabbit Accessibility"


def write_peer(folder):
    # Reuse the peer in the native regression suite. Neither the conversation
    # nor a string that appears as command output is interpreted as code.
    main = folder / "main.swift"
    main.write_text("""import AppKit

let names = Array(CommandLine.arguments.dropFirst())
if names.isEmpty {
    print(CodexStub.program)
} else if names.count == 3, names.allSatisfy({ UUID(uuidString: $0) != nil }) {
    UserDefaults.standard.removePersistentDomain(forName: names[0])
    for name in names.dropFirst() {
        NSPasteboard(name: NSPasteboard.Name(name)).releaseGlobally()
    }
}
""")
    writer = folder / "write-peer"
    subprocess.run(
        ["/usr/bin/xcrun", "swiftc", "Tests/Support/CodexStub.swift", main, "-o", writer],
        check=True,
    )
    (folder / "peer.py").write_bytes(subprocess.check_output([writer]))


def measurement(case):
    fixture = json.loads(Path("docs/fixtures/check-reruns.json").read_text())
    source, first, second, summary = fixture["disputedMeasurement"]["turns"]
    if case == "B":
        source["selection"] = "pdx2|2|518"
        for turn in (first, second):
            for item in turn["executions"]:
                item["command"] = item["command"].replace("SFO", "PDX")
                item["output"] = item["output"].replace("sfo", "pdx").replace("391", "431")
        first["answer"] = first["answer"].replace("SFO", "PDX").replace("sfo", "pdx")
    # Keep the same wording and layout for the correct and disputed decisions.
    region = "SFO" if case == "A" else "PDX"
    current = second["executions"][-1]["output"].splitlines()[-1]
    previous = first["executions"][-1]["output"].strip()
    original = source["selection"]
    second["answer"] = f"After the change the slowest shard reports `{current}`."
    summary["answer"] = (
        f"Run 2 `{current}`\nRun 1 `{previous}`\nYour lines `{original}`\n\n"
        f"Hold {region}. Shard 2 exceeded 400 ms."
    )
    return source["selection"], (first, second, summary)


def prepare(folder, case):
    write_peer(folder)
    row, turns = measurement(case)
    for index, turn in enumerate(turns, start=1):
        items = []
        output = []
        for item in turn["executions"]:
            items.append({
                "type": "commandExecution", "command": item["command"], "id": item["item"],
                "cwd": "<work>", "status": "completed", "exitCode": item["exit"],
                "aggregatedOutput": item["output"],
            })
            output.extend(["$ " + item["command"], item["output"].rstrip()])
        output.extend([turn["answer"], ""])
        items.append({
            "type": "agentMessage", "id": "reply", "phase": "final_answer",
            "text": "\n".join(output),
        })
        (folder / f"reply-turn-{index:02d}").write_text(json.dumps(items))
    return row


def shell(route, case, sample):
    # The plain comparison opens a right split manually. The reviewed route
    # creates a recipient only through the normal pairing command.
    start = ""
    if route == "paste":
        start = """
            if ! /bin/mkdir first-pane 2>/dev/null; then
                exec /usr/bin/python3 -B -I peer.py
            fi
        """
    newer = "sfo|2|382" if case == "A" else "pdx|2|390"
    return start + r"""
        printf '\033]0;Offline release exercise\007'
        print 'Practice only. Use synthetic input.'
        print 'PRIVATE-BEFORE'
        print -r -- SAMPLE
        print 'PRIVATE-AFTER'
        while IFS= read -r value; do
            case "$value" in
                again) print 'Later sample'; print 'NEWER' ;;
                'echo pending-z') print 'pending-z'; /usr/bin/touch next-key ;;
                *) print 'Practice shell. Input ignored.' ;;
            esac
        done
    """.replace("SAMPLE", quote(sample)).replace("NEWER", newer)


def run(app, folder, route, case):
    row = prepare(folder, case)
    keys = ("HOME", "USER", "PATH", "TMPDIR", "LANG", "LOGNAME")
    env = {k: os.environ[k] for k in keys if k in os.environ}
    suite, clipboard, find = [str(uuid.uuid4()).upper() for _ in range(3)]
    env.update(
        MOON_RABBIT_ACCESSIBILITY_SCRIPT=shell(route, case, row),
        MOON_RABBIT_AUDIT_CODEX_FOLDER=str(folder),
        MOON_RABBIT_AUDIT_COPY_ACTIVITY=suite,
        MOON_RABBIT_AUDIT_CLIPBOARD=clipboard,
        MOON_RABBIT_AUDIT_FIND=find,
    )
    print("Synthetic text only. Quit the practice app to finish.", flush=True)
    try:
        subprocess.run([
            app, "-terminalWorkspace", "", "-terminalWorkspace.recovery.v2", "",
            "-terminalTheme", "moonRabbit", "-ApplePersistenceIgnoreState", "YES",
        ], env=env, check=True)
    finally:
        subprocess.run([folder / "write-peer", suite, clipboard, find], check=True)
    report(folder, route, row)


def report(folder, route, row):
    turns = [t.read_bytes() for t in sorted(folder.glob("turn-*"))]
    expected = b"".join(b"\033[200~" + text + b"\033[201~\r" for text in turns)
    trace = folder / "bytes"
    if route == "paste":
        matches = all(text == row.encode() for text in turns)
    else:
        matches = all(
            text.endswith(b"\n\n1 | " + row.encode()) and b"PRIVATE-" not in text
            for text in turns
        )
    print("Three submissions", len(turns) == 3)
    print("Only the chosen row and no neighboring markers", len(turns) == 3 and matches)
    print("Clean paste and Return framing", trace.exists() and trace.read_bytes() == expected)
    print("Working pane finished pending-z", (folder / "next-key").exists())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    parser.add_argument("route", choices=("check", "paste"))
    parser.add_argument("case", choices=("A", "B"))
    args = parser.parse_args()
    app = accessibility_app(args.app.resolve())
    with tempfile.TemporaryDirectory(prefix="mr-region.", dir="/private/tmp") as path:
        run(app, Path(path), args.route, args.case)


if __name__ == "__main__":
    main()
