# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

"""Bind a clean app revision to the checkout that Xcode Cloud prepared."""

import json
import os
from pathlib import Path
import re
import subprocess
import sys

from accessibility_evidence import discover_products, report_cloud_results


def required(env, name):
    value = env[name]
    if not value:
        raise ValueError(f"Missing {name}.")
    return value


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
    return [number, source, target]


def verify_checkout(root, pr, revision):
    git = ["git", "--no-replace-objects", "-C", str(root)]
    head = subprocess.check_output([*git, "rev-parse", "HEAD"], text=True).strip()
    if head != revision:
        raise ValueError("App revision does not match the checkout.")
    if not pr:
        return
    number, source, target = pr
    # Apple checks out the target and runs git merge <source>. A fast-forward
    # is only valid when the target is demonstrably in the source history.
    if head == source:
        subprocess.run([*git, "merge-base", "--is-ancestor", target, source], check=True)
    else:
        parents = subprocess.check_output([*git, "show", "-s", "--format=%P", head], text=True)
        if parents.split() != [target, source]:
            raise ValueError("Expected a merge of the exact target and source commits.")
    print(f"Accessibility PR {number}: target {target}, source {source}, checkout {head}")


def app_revision(products):
    apps = list(products.glob("Binaries/*/Accessibility/Moon Rabbit Accessibility.app"))
    if len(apps) != 1:
        raise ValueError("Expected exactly one accessibility app.")
    stamp = apps[0] / "Contents/Resources/MoonRabbitBuildRevision.txt"
    return commit(stamp.read_bytes().decode().removesuffix("\n"))


def check(env):
    products = Path(required(env, "CI_TEST_PRODUCTS_PATH"))
    revision = app_revision(products)
    pr = pull_request(env)
    if not pr and revision != commit(env["CI_COMMIT"]):
        raise ValueError("Expected the accessibility app built from the Xcode Cloud commit.")
    print(f"Accessibility revision: {revision}")
    identity = {"build": required(env, "CI_BUILD_ID"), "revision": revision, "pr": pr}
    # Keep the manifest beside the binaries, outside the signed app.
    manifest = products / "MoonRabbitAccessibility.json"
    if env["CI_XCODEBUILD_ACTION"] == "build-for-testing":
        root = Path(required(env, "CI_PRIMARY_REPOSITORY_PATH"))
        verify_checkout(root, pr, revision)
        enumeration = discover_products(root, required(env, "CI_DERIVED_DATA_PATH"))
        with manifest.open("x", encoding="utf-8") as output:
            json.dump({"identity": identity, "enumeration": enumeration}, output)
        return 0

    record = json.loads(manifest.read_text(encoding="utf-8"))
    if record["identity"] != identity:
        raise ValueError("Test inventory does not match this build, app and pull request.")
    return report_cloud_results(Path(required(env, "CI_RESULT_BUNDLE_PATH")), record["enumeration"])


if __name__ == "__main__":
    try:
        sys.exit(check(os.environ))
    except (KeyError, OSError, TypeError, ValueError, subprocess.SubprocessError) as error:
        sys.exit(f"error: Invalid accessibility evidence: {error}")
