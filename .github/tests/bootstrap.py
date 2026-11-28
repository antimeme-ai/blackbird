#!/usr/bin/env python3
"""Offline checks for bootstrap detection; never installs host packages."""

import os
from pathlib import Path
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[2]
FUNCTIONS = (ROOT / "scripts/bootstrap").read_text().split("\nreport\n", 1)[0]


class BootstrapTests(unittest.TestCase):
    def setUp(self):
        self.scratch = tempfile.TemporaryDirectory(prefix="blackbird-bootstrap-")
        self.addCleanup(self.scratch.cleanup)
        self.root = Path(self.scratch.name)
        self.env = dict(os.environ, PATH=f"{self.root}:/usr/bin:/bin")

    def command(self, name, body):
        path = self.root / name
        path.write_text("#!/bin/sh\n" + body + "\n")
        path.chmod(0o755)
        return path

    def run_shell(self, command):
        return subprocess.run(
            ["sh", "-c", FUNCTIONS + "\n" + command],
            env=self.env,
            text=True,
            capture_output=True,
            check=False,
        )

    def test_cmake_minimum(self):
        for version, expected in (
            ("3.28.3", False), ("4.2.0", False), ("4.3.0", True),
            ("4.5.1", True), ("4.10.0", True), ("5.0.0", True),
        ):
            with self.subTest(version=version):
                self.command("cmake", f"echo 'cmake version {version}'")
                self.assertEqual(self.run_shell("has_cmake").returncode == 0, expected)

    def test_libcxx_requires_compile_and_link(self):
        compiler = self.command("clang++", "cat >/dev/null\nexit 1")
        self.assertNotEqual(self.run_shell(f'has_libcxx "{compiler}"').returncode, 0)
        self.command("clang++", "cat >/dev/null\nexit 0")
        self.assertEqual(self.run_shell(f'has_libcxx "{compiler}"').returncode, 0)

    def test_openssl_requires_argon2_headers(self):
        include = self.root / "include/openssl"
        include.mkdir(parents=True)
        (include / "opensslv.h").write_text("#define OPENSSL_VERSION_MAJOR 3\n")
        names = include / "core_names.h"
        names.write_text("")
        self.env["OPENSSL_ROOT_DIR"] = str(self.root)
        self.assertNotEqual(self.run_shell("has_openssl3").stdout.strip(), str(self.root))
        names.write_text(
            "#define OSSL_KDF_PARAM_ARGON2_MEMCOST 1\n"
            "#define OSSL_KDF_PARAM_EARLY_CLEAN 1\n"
        )
        self.assertEqual(self.run_shell("has_openssl3").stdout.strip(), str(self.root))

    def test_existing_clang_still_installs_missing_libcxx(self):
        result = self.run_shell("""
sudo() { printf '%s\\n' "$*"; }
install_llvm() { echo install-llvm; }
install_cmake() { echo install-cmake; }
install_openssl() { echo install-openssl; }
install_lua_from_source() { echo install-lua; }
missing=' libcxx cmake openssl lua'
install_debian
""")
        self.assertEqual(result.returncode, 0, result.stderr)
        for expected in (
            "install-llvm", "libc++-23-dev", "libc++abi-23-dev",
            "install-cmake", "install-openssl", "install-lua",
        ):
            self.assertIn(expected, result.stdout)
        self.assertNotIn("libssl-dev", result.stdout)

    def test_homebrew_arguments(self):
        self.command("brew", 'printf "<%s>\\n" "$@"')
        result = self.run_shell("missing=' libcxx lua openssl cmake'\ninstall_macos")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(
            result.stdout.splitlines(),
            ["<install>", "<llvm>", "<lua>", "<openssl@3>", "<cmake>"],
        )


if __name__ == "__main__":
    unittest.main()
