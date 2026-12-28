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

        (cls.root / "Prism.swift").write_text('public enum LiveSession { public static func sample() -> Int { 1 } }')
        compile_swift("-module-name", "MoonPrism", "-emit-object", "-emit-module", "-parse-as-library",
                      "Prism.swift", "-o", "Prism.o")
        compile_swift("-emit-library", "Prism.o", "-o", "libMoonPrism.dylib")
        (cls.root / "Host.swift").write_text('func host() { print("MoonPrism") }\nhost()')
        compile_swift("-module-name", "MoonRabbit", "Host.swift", "-o", "regular")
        host = "import MoonPrism\npublic func host() { print(LiveSession.sample()) }\n"
        (cls.root / "Host.swift").write_text(host + "host()")
        for name, product in (("static", "Prism.o"), ("dynamic", "libMoonPrism.dylib")):
            compile_swift("-module-name", "MoonRabbit", "-I", ".", "Host.swift", product, "-o", name)
        for name in ("SwiftTermSession", "SystemAppearanceTerminalView"):
            (cls.root / "Host.swift").write_text(host + f"public class {name} {{}}\nhost()")
            compile_swift("-module-name", "MoonRabbit", "-I", ".", "Host.swift", "Prism.o", "-o", name)
        (cls.root / "Transport.swift").write_text("public final class LocalProcess {}")
        compile_swift("-module-name", "SwiftTerm", "-emit-object", "-parse-as-library",
                      "Transport.swift", "-o", "Transport.o")
        compile_swift("-emit-library", "Transport.o", "-o", "libSwiftTerm.dylib")
        (cls.root / "Host.swift").write_text(host + "host()")
        for name, product in (("linked", "Transport.o"), ("loaded", "libSwiftTerm.dylib")):
            compile_swift("-module-name", "MoonRabbit", "-I", ".", "Host.swift", "Prism.o", product, "-o", name)
        (cls.root / "Host.swift").write_text(host)
        compile_swift("-emit-library", "-module-name", "MoonRabbit", "-I", ".", "Host.swift", "Prism.o",
                      "-Xlinker", "-install_name", "-Xlinker", "@rpath/Moon Rabbit.debug.dylib",
                      "-o", "Moon Rabbit.debug.dylib")
        (cls.root / "Stub.swift").write_text('print("Debug")')
        compile_swift("Stub.swift", "Moon Rabbit.debug.dylib", "-o", "Moon Rabbit")
        (cls.root / "regular.debug.dylib").symlink_to("Moon Rabbit.debug.dylib")

    def inspect(self, name, config):
        return subprocess.run(
            ["bash", CHECK.resolve(), name, config, "inspection.log"], cwd=self.root,
            text=True, capture_output=True, timeout=30,
        )

    def test_every_app_must_link_prism(self):
        for name in ("regular", "static", "dynamic"):
            for config in ("Debug", "Accessibility", "Release"):
                with self.subTest(name=name, config=config):
                    result = self.inspect(name, config)
                    expected = name != "regular"
                    self.assertEqual(result.returncode == 0, expected, result.stderr)
                    if not expected:
                        self.assertIn("Moon Prism linkage", result.stderr)

    def test_unoptimized_builds_follow_the_linked_debug_dylib(self):
        for config in ("Debug", "Accessibility"):
            result = self.inspect("Moon Rabbit", config)
            self.assertEqual(result.returncode, 0, result.stderr)

    def test_app_with_both_engines_fails(self):
        for name in ("SwiftTermSession", "SystemAppearanceTerminalView"):
            result = self.inspect(name, "Release")
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("legacy SwiftTerm adapter", result.stderr)

    def test_even_the_old_transport_must_stay_in_the_test_bundle(self):
        for name in ("linked", "loaded"):
            with self.subTest(name=name):
                result = self.inspect(name, "Release")
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("SwiftTerm linkage", result.stderr)

    def test_missing_host_symbols_cannot_pass_as_release(self):
        result = self.inspect("Prism.o", "Release")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("No defined Moon Rabbit symbols", result.stderr)
