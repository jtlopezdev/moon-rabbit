# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

"""Bind a clean app revision to the checkout that Xcode Cloud prepared."""

import os
from pathlib import Path
import re
import subprocess
import sys


RECEIPT = "MoonRabbitCloudPR.txt"


def commit(value):
    if not re.fullmatch("[0-9a-f]{40}", value):
        raise ValueError("Missing or invalid full Git revision.")
    return value


def pull_request(env):
    if not any(key.startswith("CI_PULL_REQUEST_") for key in env):
        return None
    number = env["CI_PULL_REQUEST_NUMBER"]
    source = commit(env["CI_PULL_REQUEST_SOURCE_COMMIT"])
    target = commit(env["CI_PULL_REQUEST_TARGET_COMMIT"])
    if not re.fullmatch("[1-9][0-9]*", number) or source != env["CI_COMMIT"] or source == target:
        raise ValueError("Inconsistent Xcode Cloud pull request.")
    return number, source, target


def receipt(env, pr, revision):
    build = env["CI_BUILD_ID"]
    if not build or build.split() != [build]:
        raise ValueError("Missing or invalid Xcode Cloud build ID.")
    return (" ".join((build, *pr, revision)) + "\n").encode()


def record_checkout(root, env):
    pr = pull_request(env)
    if not pr:
        return
    number, source, target = pr
    git = ["git", "--no-replace-objects", "-C", str(root)]
    head = commit(subprocess.check_output([*git, "rev-parse", "HEAD"], text=True).strip())
    # Apple checks out the target and runs git merge <source>. A fast-forward
    # is only valid when the target is demonstrably in the source history.
    if head == source:
        subprocess.run([*git, "merge-base", "--is-ancestor", target, source], check=True)
    else:
        parents = subprocess.check_output([*git, "show", "-s", "--format=%P", head], text=True)
        if parents.split() != [target, source]:
            raise ValueError("Expected a merge of the exact target and source commits.")
    print(f"Accessibility PR {number}: target {target}, source {source}, checkout {head}")
    (root / ".build" / RECEIPT).write_bytes(receipt(env, pr, head))


def verify_app(products, env):
    apps = list(products.glob("Binaries/*/Accessibility/Moon Rabbit Accessibility.app"))
    if len(apps) != 1:
        raise ValueError("Expected exactly one accessibility app.")
    resources = apps[0] / "Contents/Resources"
    stamp = (resources / "MoonRabbitBuildRevision.txt").read_bytes()
    revision = commit(stamp.decode().removesuffix("\n"))
    pr = pull_request(env)
    if pr:
        if (resources / RECEIPT).read_bytes() != receipt(env, pr, revision):
            raise ValueError("App revision does not match the verified PR checkout.")
    elif (resources / RECEIPT).exists() or revision != commit(env["CI_COMMIT"]):
        raise ValueError("Expected the accessibility app built from the Xcode Cloud commit.")
    print(f"Accessibility revision: {revision}")


if __name__ == "__main__":
    try:
        if sys.argv[1] == "checkout":
            record_checkout(Path(os.environ["CI_PRIMARY_REPOSITORY_PATH"]), os.environ)
        elif sys.argv[1] == "verify":
            verify_app(Path(os.environ["CI_TEST_PRODUCTS_PATH"]), os.environ)
        else:
            raise ValueError("Unknown revision check.")
    except (KeyError, OSError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(f"error: Invalid accessibility revision: {error}")
