# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import unittest

from partition_tests import TESTS_PER_HOST, partition_tests


def enumeration(identifiers):
    return {
        "errors": [],
        "values": [{"enabledTests": [{"identifier": name} for name in identifiers]}],
    }


class TestBatches(unittest.TestCase):
    def test_every_discovered_test_runs_once_in_order(self):
        identifiers = [
            f"MoonRabbitTests/TerminalWindowTests/test{index}(argument:)"
            for index in range(2 * TESTS_PER_HOST + 1)
        ]
        self.assertEqual(
            partition_tests(enumeration(identifiers)),
            [identifiers[:TESTS_PER_HOST], identifiers[TESTS_PER_HOST:-1], identifiers[-1:]],
        )

    def test_an_empty_or_duplicated_enumeration_fails(self):
        for identifiers in ([], ["test()", "test()"]):
            with self.subTest(identifiers=identifiers), self.assertRaises(ValueError):
                partition_tests(enumeration(identifiers))
