#!/bin/bash
# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

set -euo pipefail

[[ "${CI_XCODE_SCHEME:-}" == MoonRabbitAccessibility ]] || exit 0
case "${CI_XCODEBUILD_ACTION:-}" in
    build-for-testing|test-without-building) ;;
    *) exit 0 ;;
esac

# Apple stages ci_scripts and its linked files on the test host without the checkout.
cd "$(dirname "$0")"
exec python3 -B cloud_accessibility.py
