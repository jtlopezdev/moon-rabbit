# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from script_fixture import ScriptCase, NONZERO


CHECK = Path(__file__).with_name("check-prism-linkage")


class PrismLinkageTests(ScriptCase):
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

    def inspect(self, names, configurations, error=None):
        for name in names:
            for config in configurations:
                with self.subTest(name=name, config=config):
                    self.command("bash", CHECK.resolve(), name, config, "inspection.log", cwd=self.root,
                                 status=NONZERO if error else 0, error=error, timeout=30)

    def test_every_app_must_link_prism(self):
        configs = ("Debug", "Accessibility", "Release")
        self.inspect(["regular"], configs, "Moon Prism linkage")
        self.inspect(["static", "dynamic"], configs)

    def test_unoptimized_builds_follow_the_linked_debug_dylib(self):
        self.inspect(["Moon Rabbit"], ["Debug", "Accessibility"])

    def test_app_with_both_engines_fails(self):
        self.inspect(["SwiftTermSession", "SystemAppearanceTerminalView"], ["Release"], "legacy SwiftTerm adapter")

    def test_even_the_old_transport_must_stay_in_the_test_bundle(self):
        self.inspect(["linked", "loaded"], ["Release"], "SwiftTerm linkage")

    def test_missing_host_symbols_cannot_pass_as_release(self):
        self.inspect(["Prism.o"], ["Release"], "No defined Moon Rabbit symbols")
