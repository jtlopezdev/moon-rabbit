#!/bin/bash
# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

set -euo pipefail

# Xcode Cloud builds and tests on separate machines. Only the test host has the result bundle.
[[ "${CI_XCODE_SCHEME:-}" == MoonRabbitAccessibility && "${CI_XCODEBUILD_ACTION:-}" == test-without-building ]] ||
    exit 0

if [[ -z "${CI_TEST_PRODUCTS_PATH:-}" || -z "${CI_RESULT_BUNDLE_PATH:-}" ]]; then
    echo 'error: Missing Xcode Cloud test products or result bundle.' >&2
    exit 1
fi
# Apple stages ci_scripts and its linked files without the source checkout.
cd "$(dirname "$0")"
python3 -B cloud_revision.py verify
exec python3 -B accessibility_evidence.py "$CI_RESULT_BUNDLE_PATH" "$CI_TEST_PRODUCTS_PATH"
