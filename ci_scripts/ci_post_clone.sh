#!/bin/bash
# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

set -euo pipefail

# The Xcode project references SwiftTerm as a local package before the build starts.
root="${CI_PRIMARY_REPOSITORY_PATH:?}"
bash "$root/scripts/prepare-swiftterm"
if [[ "${CI_XCODE_SCHEME:-}" == MoonRabbitAccessibility ]]; then
    python3 -B "$root/ci_scripts/cloud_revision.py" checkout
fi
