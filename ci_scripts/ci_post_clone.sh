#!/bin/bash
# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

set -euo pipefail

# The Xcode project references SwiftTerm as a local package before the build starts.
exec bash "${CI_PRIMARY_REPOSITORY_PATH:?}/scripts/prepare-swiftterm"
