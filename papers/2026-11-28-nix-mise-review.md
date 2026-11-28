# Nix/mise delivery review

Independent read-only review of the fork's build/install changes against current
upstream, 2026-11-28. One review and targeted remediation; no production C++ or Lua
behavior rewrite. The first review attempt failed authentication before execution;
the replacement reviewer completed the same scope.

| Finding | Resolution | Direct check |
| --- | --- | --- |
| Source install smoke expects the old version format | Match upstream's semantic version and parenthesized source revision | Source Nix install check |
| Ubuntu's CMake cannot discover Lua 5.5 | Require CMake 4.3; bootstrap checksum-verified CMake 4.5.1 when needed | Version boundary fixtures and portable CMake configure |
| Ubuntu's OpenSSL 3.0 lacks Argon2 headers | Check required header capabilities; build pinned OpenSSL 3.5.9 in a private static prefix; discover that prefix in CMake | Old/new header fixtures and Nix OpenSSL build |
| NixOS lacks hardcoded `/usr/bin` runtime tools | Substitute source-package curl/OpenSSL/SSH/Git/SQLite defaults with store executables | Source build and closure inspection |
| Existing clang hides missing libc++ | Compile/link a C++23 `std::expected` probe; install libc++ independently | Failure/success compiler fixtures, mocked apt selection and actual Nix shell probe |

Prebuilt Linux packages and direct CMake builds retain upstream's FHS runtime
paths. The documentation explicitly directs NixOS users to the default source
package. No FHS emulation layer, native transport rewrite, or host symlinks were
introduced.

Bootstrap fixtures live in `.github/tests/bootstrap.py` and run in the macOS/Linux
Nix CI matrix. They never install host packages. Native apt provisioning itself
was not executed on this macOS host.

The operator approved a per-command commit-hook exception because the tracked
qualification profile requires absent, machine-specific Homebrew paths.
Nix/tooling checks do not claim the full `scripts/rigor` source qualification.

## Complexity

No repository-native shell complexity gate exists. Lizard's C++ parser gives
useful counts for brace-bodied shell functions but stops at subshell functions,
so these are manual decision counts, including short-circuit conditions.

| Bootstrap function | Before | After |
| --- | ---: | ---: |
| `has_openssl3` | 4 | 6 |
| `report` | 8 | 8 |
| `install_debian` | 3 | 7 |
| `report_compiler` (extracted) | — | 3 |
| `has_libcxx` | — | 1 |
| `install_llvm` (extracted) | — | 1 |

Installation procedures remain separate from read-only detection. Existing
compiler, Lua and host-install selection behavior is preserved except for the
five explicitly repaired prerequisite defects.
