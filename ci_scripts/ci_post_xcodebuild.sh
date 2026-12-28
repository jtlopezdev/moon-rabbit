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
products="$CI_TEST_PRODUCTS_PATH"
stamps=("$products"/Binaries/*/"Accessibility/Moon Rabbit Accessibility.app/Contents/Resources/MoonRabbitBuildRevision.txt")
if [[ ! "${CI_COMMIT:-}" =~ ^[0-9a-f]{40}$ || ${#stamps[@]} != 1 || ! -f "${stamps[0]}" ||
    "$(<"${stamps[0]}")" != "$CI_COMMIT" ]]; then
    echo 'error: Expected one accessibility app built from the Xcode Cloud commit.' >&2
    exit 1
fi

# Apple stages ci_scripts and its linked files on this host without the source checkout.
cd "$(dirname "$0")"
scratch=$(mktemp -d "${TMPDIR:-/tmp}/moon-rabbit-discovery.XXXXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
echo "Accessibility revision: $CI_COMMIT"
xcodebuild test-without-building -testProductsPath "$products" -destination 'platform=macOS,arch=arm64' \
    -parallel-testing-enabled NO -derivedDataPath "$scratch/DerivedData" \
    -enumerate-tests -test-enumeration-style flat -test-enumeration-format json \
    -test-enumeration-output-path "$scratch/tests.json"
python3 -B partition_accessibility.py "$scratch"
python3 -B check_test_results.py --timings "$scratch/all" "$CI_RESULT_BUNDLE_PATH"
