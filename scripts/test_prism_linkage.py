# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
import unittest


CHECK = Path(__file__).with_name("check-prism-linkage")


class PrismLinkageTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        scratch = TemporaryDirectory()
        cls.addClassCleanup(scratch.cleanup)
        cls.root = Path(scratch.name)

        def compile_swift(*args):
            subprocess.run(
                ["xcrun", "swiftc", "-warnings-as-errors", "-module-cache-path", "cache", *args],
                cwd=cls.root, check=True, timeout=60,
            )

        (cls.root / "Prism.swift").write_text('public func sample() -> String { "ABC" }')
        compile_swift("-module-name", "MoonPrism", "-emit-object", "-emit-module", "-parse-as-library",
                      "Prism.swift", "-o", "Prism.o")
        compile_swift("-emit-library", "Prism.o", "-o", "libMoonPrism.dylib")
        (cls.root / "Host.swift").write_text('func host() { print("MoonPrism") }\nhost()')
        compile_swift("-module-name", "MoonRabbit", "Host.swift", "-o", "regular")
        (cls.root / "Host.swift").write_text('import MoonPrism\nfunc host() { print(sample()) }\nhost()')
        for name, product in (("static", "Prism.o"), ("dynamic", "libMoonPrism.dylib")):
            compile_swift("-module-name", "MoonRabbit", "-I", ".", "Host.swift", product, "-o", name)

    def inspect(self, name, config):
        return subprocess.run(
            ["bash", CHECK.resolve(), name, config, "inspection.log"], cwd=self.root,
            text=True, capture_output=True, timeout=30,
        )

    def test_only_experimental_may_link_prism_and_must_link_it(self):
        for name in ("regular", "static", "dynamic"):
            for config in ("Experimental", "Release"):
                with self.subTest(name=name, config=config):
                    result = self.inspect(name, config)
                    expected = (name == "regular") == (config == "Release")
                    self.assertEqual(result.returncode == 0, expected, result.stderr)
                    if not expected:
                        self.assertIn("Moon Prism linkage", result.stderr)

    def test_missing_host_symbols_cannot_pass_as_release(self):
        result = self.inspect("Prism.o", "Release")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("No defined Moon Rabbit symbols", result.stderr)
