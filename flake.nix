{
  description = "Blackbird native coding harness";
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { self, nixpkgs }:
    let
      systems = [
        "aarch64-darwin"
        "aarch64-linux"
        "x86_64-linux"
      ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in
    {
      packages = forAllSystems (
        pkgs:
        let
          inherit (pkgs) lib;
          rev = self.shortRev or self.dirtyShortRev or "unknown";
          tools = [
            "blackbird"
            "blackbird-candidate"
            "blackbird-auth"
            "blackbird-workflow"
            "blackbird-colleague"
            "blackbird-job-runner"
            "blackbird-archive"
            "blackbird-resource-sampler"
            "blackbird-raw-reader"
            "blackbird-token-usage"
          ];
        in
        rec {
          default = blackbird;
          blackbird = pkgs.llvmPackages_23.libcxxStdenv.mkDerivation (finalAttrs: {
            pname = "blackbird";
            version = "0-unstable-${rev}";
            src = lib.cleanSource ./.;
            nativeBuildInputs = with pkgs; [
              cmake
              ninja
              python3
              cargo
              rustc
              rustPlatform.cargoSetupHook
              makeWrapper
            ];
            buildInputs = [
              pkgs.lua5_5
              pkgs.openssl
            ];
            cargoDeps = pkgs.rustPlatform.importCargoLock {
              lockFile = ./crates/blackbird-p2p/Cargo.lock;
            };
            cargoRoot = "crates/blackbird-p2p";
            # The libc++ wrapper already supplies -stdlib=libc++.
            env.NIX_CFLAGS_COMPILE = lib.optionalString pkgs.stdenv.hostPlatform.isLinux "-Wno-unused-command-line-argument";
            postPatch = ''
              substituteInPlace CMakeLists.txt \
                --replace-fail 'set(BLACKBIRD_GIT_COMMIT "unknown")' 'set(BLACKBIRD_GIT_COMMIT "${rev}")'
              # NixOS has no /usr/bin; retain these tools in the runtime closure.
              substituteInPlace include/blackbird/{openai,provider_auth}.hpp \
                --replace-fail '"/usr/bin/curl"' '"${lib.getExe pkgs.curl}"'
              substituteInPlace include/blackbird/provider_auth.hpp \
                --replace-fail '"/usr/bin/openssl"' '"${lib.getExe pkgs.openssl}"'
              substituteInPlace include/blackbird/peer_identity.hpp \
                --replace-fail '"/usr/bin/ssh-keygen"' '"${pkgs.openssh}/bin/ssh-keygen"'
              substituteInPlace include/blackbird/party_dispatch.hpp \
                --replace-fail '"/usr/bin/ssh"' '"${pkgs.openssh}/bin/ssh"'
              substituteInPlace src/{observations,worktree_lease}.cpp \
                --replace-fail '"/usr/bin/git"' '"${lib.getExe pkgs.gitMinimal}"'
              substituteInPlace src/sqlite_workbench.cpp \
                --replace-fail '"/usr/bin/sqlite3"' '"${lib.getExe pkgs.sqlite}"'
              substituteInPlace include/blackbird/decision_models.hpp \
                --replace-fail 'curl_executable = "curl"' 'curl_executable = "${lib.getExe pkgs.curl}"'
            '';
            resourceRoot = "${placeholder "out"}/lib/blackbird/share/blackbird";
            cmakeFlags = [
              "-DCMAKE_BUILD_TYPE=Release"
              "-DBLACKBIRD_DEBUG=OFF"
              "-DBLACKBIRD_ENABLE_IROH=on"
              "-DBLACKBIRD_STATIC_OPENSSL=off"
              "-DBLACKBIRD_STATIC_LUA=off"
              "-DOPENSSL_ROOT_DIR=${lib.getDev pkgs.openssl};${lib.getLib pkgs.openssl}"
              "-DLUA_INCLUDE_DIR=${pkgs.lua5_5}/include"
              "-DLUA_LIBRARY=${lib.getLib pkgs.lua5_5}/lib/liblua${pkgs.stdenv.hostPlatform.extensions.sharedLibrary}"
              "-DBLACKBIRD_RESOURCE_ROOT=${finalAttrs.resourceRoot}"
            ];
            ninjaFlags = tools;
            installPhase = ''
              runHook preInstall
              home="$out/lib/blackbird"
              mkdir -p "$home/bin" "$home/scripts" "$resourceRoot"
              install -m755 ${lib.concatStringsSep " " tools} "$home/bin/"
              cp -R "$src/programs" "$src/assets" "$src/profiles" "$resourceRoot/"
              install -m755 "$src/scripts/blackbird" "$home/scripts/blackbird"
              makeWrapper "$home/scripts/blackbird" "$out/bin/blackbird" \
                --set-default BLACKBIRD_SPRITE_ASSET "$resourceRoot/assets/sr71.png"
              runHook postInstall
            '';
            doInstallCheck = true;
            installCheckPhase = ''
              runHook preInstallCheck
              export HOME="$TMPDIR/home" BLACKBIRD_AUTH_HOME="$TMPDIR/auth"
              mkdir -p "$HOME"
              "$out/bin/blackbird" --version > "$TMPDIR/version"
              grep -F '(${rev}, lua 5.5.1,' "$TMPDIR/version"
              "$out/bin/blackbird" --help >/dev/null
              "$out/bin/blackbird" auth providers >/dev/null
              cat > "$TMPDIR/smoke.lua" <<'LUA'
              local result = blackbird.call('exec', {argv={'/bin/sh', '-c', 'exit 0'}, pty=true})
              assert(result.exit_code == 0, 'PTY helper failed')
              print('BLACKBIRD_INSTALL_SMOKE')
              LUA
              "$out/bin/blackbird" --plain --session "$TMPDIR/session" \
                --workflow "$TMPDIR/smoke.lua" --once offline-install-smoke > "$TMPDIR/smoke.out"
              grep -q BLACKBIRD_INSTALL_SMOKE "$TMPDIR/smoke.out"
              runHook postInstallCheck
            '';
            meta = {
              description = "Native C++23 and Lua coding harness";
              homepage = "https://github.com/antimeme-ai/blackbird";
              license = lib.licenses.mit;
              mainProgram = "blackbird";
              platforms = systems;
            };
          });
        }
      );

      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell.override { stdenv = pkgs.llvmPackages_23.libcxxStdenv; } {
          inputsFrom = [ self.packages.${pkgs.stdenv.hostPlatform.system}.blackbird ];
          packages = [
            pkgs.llvmPackages_23.clang-tools
            pkgs.lua-language-server
            pkgs.stylua
          ];
          shellHook = ''
            export CC=${pkgs.llvmPackages_23.libcxxStdenv.cc}/bin/clang
            export CXX=${pkgs.llvmPackages_23.libcxxStdenv.cc}/bin/clang++
            export OPENSSL_ROOT_DIR=${pkgs.lib.getDev pkgs.openssl}:${pkgs.lib.getLib pkgs.openssl}
            export LUA_DIR=${pkgs.lua5_5}
            ${pkgs.lib.optionalString pkgs.stdenv.hostPlatform.isLinux ''export NIX_CFLAGS_COMPILE="''${NIX_CFLAGS_COMPILE:-} -Wno-unused-command-line-argument"''}
          '';
        };
      });
      checks = forAllSystems (pkgs: {
        inherit (self.packages.${pkgs.stdenv.hostPlatform.system}) blackbird;
      });
      formatter = forAllSystems (pkgs: pkgs.nixfmt);
    };
}
