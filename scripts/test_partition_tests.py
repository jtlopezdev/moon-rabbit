# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import unittest

from partition_tests import TESTS_PER_HOST, partition_tests, selected_tests


def enumeration(identifiers):
    return {
        "errors": [],
        "values": [{"enabledTests": [{"identifier": name} for name in identifiers]}],
    }


class TestBatches(unittest.TestCase):
    def test_optimized_selection_uses_the_same_hosts_and_validation(self):
        identifiers = [
            f"MoonRabbitTests/TerminalWindowTests/test{index}(argument:)"
            for index in range(TESTS_PER_HOST * 2)
        ]
        self.assertEqual(selected_tests("\n".join(identifiers) + "\n"), partition_tests(enumeration(identifiers)))
        for text in ("", "test()\n\ntest2()", "test()\ntest()"):
            with self.subTest(text=text), self.assertRaises(ValueError):
                selected_tests(text)

    def test_every_discovered_test_runs_once_in_order(self):
        identifiers = [
            f"MoonRabbitTests/PolicyTests/test{index}()"
            for index in range(2 * TESTS_PER_HOST + 1)
        ]
        self.assertEqual(
            partition_tests(enumeration(identifiers)),
            [identifiers[:TESTS_PER_HOST], identifiers[TESTS_PER_HOST:-1], identifiers[-1:]],
        )

    def test_even_single_window_methods_share_the_appkit_budget(self):
        # Two observed stalls involved 40 and 34 methods, respectively.
        for total, repeated in [(40, 8), (34, 14)]:
            identifiers = [
                f"MoonRabbitTests/TerminalWindowTests/test{index}({'value:' if index < repeated else ''})"
                for index in range(total)
            ]
            with self.subTest(total=total):
                half = TESTS_PER_HOST // 2
                expected = [identifiers[:half], identifiers[half:]]
                self.assertEqual(partition_tests(enumeration(identifiers)), expected)
                self.assertEqual(selected_tests("\n".join(identifiers)), expected)

    def test_parameterized_window_tests_reserve_space_for_repeated_fixtures(self):
        identifiers = [
            f"MoonRabbitTests/TerminalWindowTests/test{index}(argument:)"
            for index in range(TESTS_PER_HOST + 1)
        ]
        half = TESTS_PER_HOST // 2
        self.assertEqual(
            partition_tests(enumeration(identifiers)),
            [identifiers[:half], identifiers[half:-1], identifiers[-1:]],
        )

    def test_window_matrix_moves_intact_when_only_one_slot_remains(self):
        policy = [f"MoonRabbitTests/PolicyTests/test{index}(value:)" for index in range(TESTS_PER_HOST - 1)]
        windows = [
            "MoonRabbitTests/TerminalWindowTests/delayedInputRequiresTheOriginalRecipient(_:replacing:)",
            "MoonRabbitTests/TerminalWindowTests/next()",
        ]
        self.assertEqual(partition_tests(enumeration(policy + windows)), [policy, windows])

    def test_multi_argument_window_matrix_needs_room_for_all_its_fixtures(self):
        prefix = [f"MoonRabbitTests/PolicyTests/test{index}(a:b:)" for index in range(TESTS_PER_HOST - 10)]
        matrix = "MoonRabbitTests/TerminalWindowTests/closingAReplacedLoginShellRequiresConsent(_:reportsWorking:)"
        single = "MoonRabbitTests/TerminalWindowTests/next()"
        self.assertEqual(partition_tests(enumeration(prefix + [matrix, single])), [prefix + [matrix], [single]])
        self.assertEqual(partition_tests(enumeration(prefix + [single, matrix])), [prefix + [single], [matrix]])

    def test_an_empty_or_duplicated_enumeration_fails(self):
        for identifiers in ([], ["test()", "test()"]):
            with self.subTest(identifiers=identifiers), self.assertRaises(ValueError):
                partition_tests(enumeration(identifiers))
