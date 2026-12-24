{
  description = "Sonsei PloverHID patch repository, firmware build, and official keyscanner for Bazecor";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-25.05";

  outputs = { self, nixpkgs }:
    let
      systems = [ "aarch64-darwin" "x86_64-darwin" "aarch64-linux" "x86_64-linux" ];
      forAllSystems = nixpkgs.lib.genAttrs systems;
      environmentFor = system:
        let
          pkgs = import nixpkgs { inherit system; };
          python = pkgs.python3.withPackages (p: [ p.numpy p.intelhex ]);
          sdkArchive = pkgs.fetchurl {
            url = "https://developer.nordicsemi.com/nRF5_SDK/nRF5_SDK_v17.x.x/nRF5_SDK_17.1.0_ddde560.zip";
            hash = "sha256-W/4450TDn9fzDhAHe6Et8wbvkfNoiUeV1qPnpi3GgGE=";
          };
          sdk = pkgs.runCommand "nrf5-sdk-17.1.0" { nativeBuildInputs = [ pkgs.unzip ]; } ''
            mkdir -p "$out"
            unzip -q ${sdkArchive} -d "$out"
          '';
          keyscanner = pkgs.fetchurl {
            url = "https://github.com/Dygmalab/Firmware-release/releases/download/Sonsei_v1.2.0/keyscanner.bin";
            hash = "sha256-4U1HggnMofTcfBY8lO1yJ5Z0bVSTZNZ5FgU2Ca98LAE=";
          };
          buildTools = [ pkgs.gcc-arm-embedded-13 pkgs.gnumake python ];
          yarnPkg = pkgs.yarn.override { nodejs = pkgs.nodejs_22; };
          bazecorTools = [
            pkgs.nodejs_22
            yarnPkg
            pkgs.python3
            pkgs.gnumake
            pkgs.pkg-config
            pkgs.rsync
            pkgs.gnupatch
            pkgs.coreutils
          ] ++ pkgs.lib.optionals pkgs.stdenv.hostPlatform.isLinux [
            pkgs.stdenv.cc
            pkgs.systemd
            pkgs.libusb1
          ];
          bazecorStageScript = ''
            if [[ ! -f "$PWD/Bazecor/package.json" || ! -d "$PWD/patches/Bazecor" ]]; then
              echo "Run this command from the sonsei-ploverhid repository root with Bazecor initialized." >&2
              exit 1
            fi
            work="$PWD/build/bazecor-work"
            mkdir -p "$work"
            rsync -a --delete \
              --exclude='.git' \
              --exclude='node_modules' \
              --exclude='out' \
              --exclude='.webpack' \
              --exclude='dist' \
              --exclude='.yarn-lock.sha256' \
              "$PWD/Bazecor/" "$work/"
            chmod -R u+w "$work"
            shopt -s nullglob
            for p in "$PWD/patches/Bazecor"/*.patch; do
              echo "[patch] ''${p#"$PWD/"} -> build/bazecor-work"
              patch -d "$work" -p1 --batch --forward < "$p"
            done
            shopt -u nullglob
            lock_hash="$(sha256sum "$work/yarn.lock" | cut -d' ' -f1)"
            if [[ ! -d "$work/node_modules" || ! -f "$work/.yarn-lock.sha256" || "$(cat "$work/.yarn-lock.sha256")" != "$lock_hash" ]]; then
              echo "[yarn] Installing Bazecor dependencies in build/bazecor-work..."
              (cd "$work" && yarn install --frozen-lockfile)
              printf '%s\n' "$lock_hash" > "$work/.yarn-lock.sha256"
            fi
          '';
          bazecorRun = pkgs.writeShellApplication {
            name = "bazecor-run";
            runtimeInputs = bazecorTools;
            text = ''
              ${bazecorStageScript}
              cd "$work"
              exec yarn start "$@"
            '';
          };
          bazecorBuild = pkgs.writeShellApplication {
            name = "bazecor-build";
            runtimeInputs = bazecorTools;
            text = ''
              ${bazecorStageScript}
              cd "$work"
              if [[ "''${1:-}" == "--make" ]]; then
                shift
                NODE_ENV=development yarn make-dev "$@"
              else
                NODE_ENV=development yarn package "$@"
              fi
              echo "Bazecor build output: $work/out"
            '';
          };
          bazecorTest = pkgs.writeShellApplication {
            name = "bazecor-test";
            runtimeInputs = bazecorTools;
            text = ''
              ${bazecorStageScript}
              cd "$work"
              exec yarn test --run "$@"
            '';
          };
          # The vendored tests predate the current Keyboardio bundle layout.
          keyboardioBundle = pkgs.fetchFromGitHub {
            owner = "keyboardio";
            repo = "Kaleidoscope-Bundle-Keyboardio";
            rev = "9c65fb559e850794ea48c1ecb1162a643f60243e";
            hash = "sha256-rKo62ZKOTnFC4tqezYZgrLPiL1enkh1JiCAJ7kV4OLc=";
          };
          keyboardioBuildTools = pkgs.fetchFromGitHub {
            owner = "keyboardio";
            repo = "Kaleidoscope-Build-Tools";
            rev = "2a9cbc0e046c7be30dea132274e740e2295c152c";
            hash = "sha256-XP4409LjhTuuhvrtMff3af6UVUDSj6UJPaUhvnGcWtM=";
          };
          keyboardioHID = pkgs.fetchFromGitHub {
            owner = "keyboardio";
            repo = "KeyboardioHID";
            rev = "dccbd8782ebc2c035a200c97abca9f0f3782d96f";
            hash = "sha256-RA+kU3roGulZ74K/IdNW8/qnEHtHj2hTsGjZS5Z2nec=";
          };
          keyboardioScanner = pkgs.fetchFromGitHub {
            owner = "keyboardio";
            repo = "KeyboardioScanner";
            rev = "2090cd426cae25b07c0ce3a6b7365b95c21dd87b";
            hash = "sha256-jZzmozp6iVZQOGlry/tBhaxUi7yy9JnMiHFjDPpZOCk=";
          };
          arduinoBuilder = pkgs.buildGoModule {
            pname = "arduino-builder";
            version = "1.6.1";
            src = pkgs.fetchFromGitHub {
              owner = "arduino";
              repo = "arduino-builder";
              rev = "c2cfd40381d6f082e59fab546e1dd3fed6a19812";
              hash = "sha256-J70Y9H+JPsrB8b3C+GvkCcgZRZCfS1wH8WZTjULsqIc=";
            };
            vendorHash = "sha256-88JgNESeM2IKI+WXGGSojeNfpNI7RWcge+Zr1q+0eII=";
            subPackages = [ "." ];
            doCheck = false;
            # Arduino's GCC-only fallback otherwise mistakes Clang's entire
            # "'header.h' file not found" diagnostic for a library name.
            preBuild = ''
              substituteInPlace vendor/github.com/arduino/arduino-cli/legacy/builder/includes_finder_with_regexp.go \
                --replace-fail 'return strings.TrimSpace(splittedLine[i+1])' \
                  'return strings.Trim(strings.TrimSuffix(strings.TrimSpace(splittedLine[i+1]), " file not found"), "\x27")'
            '';
          };
          testTools = [
            pkgs.stdenv.cc pkgs.cmake pkgs.gnumake pkgs.perl
            pkgs.coreutils pkgs.findutils pkgs.gnused pkgs.gnugrep pkgs.gnutar
            pkgs.ctags arduinoBuilder
          ];
          simulatorTest = pkgs.writeShellApplication {
            name = "sonsei-test";
            runtimeInputs = testTools;
            text = ''
              source="$PWD/NeuronWireless_sonsei/libraries/kaleidoscope_adapter/kaleidoscope"
              if [[ ! -f "$source/tests/Makefile" || $# -gt 1 ]]; then
                echo "Usage from the sonsei-ploverhid repository root: sonsei-test [tests/path]" >&2
                exit 1
              fi
              selection="''${1:-tests}"
              if [[ "$selection" != tests && "$selection" != tests/* ]] ||
                 [[ "$selection" == *..* || ! -d "$source/$selection" ]]; then
                echo "Expected an existing directory under tests/." >&2
                exit 1
              fi

              # Each invocation gets fresh sources and caches. Never compile the
              # bundle's Kaleidoscope or reuse objects from a different compiler.
              mkdir -p build
              work=$(mktemp -d "$PWD/build/keyboardio-tests.XXXXXX")
              export BOARD_HARDWARE_PATH="$work/hardware"
              bundle="$BOARD_HARDWARE_PATH/keyboardio"
              mkdir -p "$bundle"
              cp -R ${keyboardioBundle}/. "$bundle/"
              chmod -R u+w "$bundle"
              cp -R ${keyboardioBuildTools}/. "$bundle/build-tools/"
              cp -R ${keyboardioHID}/. "$bundle/avr/libraries/KeyboardioHID/"
              cp -R ${keyboardioScanner}/. "$bundle/avr/libraries/KeyboardioScanner/"
              kaleidoscope="$bundle/avr/libraries/Kaleidoscope"
              mkdir -p "$kaleidoscope"
              tar -C "$source" --exclude=.git --exclude=_build \
                --exclude=testing/googletest/build -cf - . | tar -C "$kaleidoscope" -xf -
              chmod -R u+w "$bundle"
              chmod u+x "$kaleidoscope/bin/kaleidoscope-builder"

              export ARDUINO_PATH="$work/arduino"
              export ARDUINO_BUILDER=${arduinoBuilder}/bin/arduino-builder
              export ARDUINO_BUILDER_TOOLS_PATH="$ARDUINO_PATH/tools-builder"
              export ARDUINO_TOOLS_PATH="$ARDUINO_PATH/hardware/tools"
              export ARDUINO_PACKAGE_PATH="$work/packages"
              export ARDUINO_LOCAL_LIB_PATH="$work/sketchbook"
              export KALEIDOSCOPE_TEMP_PATH="$work/cache"
              export CCACHE_NOT_SUPPORTED=1
              export COMPILER_PATH=${pkgs.stdenv.cc}/bin/
              export CC=cc
              export CXX=c++
              ${pkgs.lib.optionalString pkgs.stdenv.hostPlatform.isDarwin ''
              export DEVELOPER_DIR=${pkgs.apple-sdk}
              export SDKROOT=${pkgs.apple-sdk.sdkroot}
              ''}
              mkdir -p "$ARDUINO_TOOLS_PATH" "$ARDUINO_PATH/libraries" \
                "$ARDUINO_BUILDER_TOOLS_PATH/ctags/5.8-arduino11"
              ln -s ${pkgs.ctags}/bin/ctags "$ARDUINO_BUILDER_TOOLS_PATH/ctags/5.8-arduino11/ctags"
              cat > "$bundle/virtual/platform.local.txt" <<'PLATFORM'
              compiler.path=${pkgs.stdenv.cc}/bin/
              compiler.path.macosx=${pkgs.stdenv.cc}/bin/
              tools.ctags.cmd.path=${pkgs.ctags}/bin/ctags
              ${pkgs.lib.optionalString pkgs.stdenv.hostPlatform.isDarwin ''
              recipe.c.combine.pattern.macosx="${pkgs.stdenv.cc.bintools.bintools}/bin/libtool" -static -o "{build.path}/{build.project_name}.a" {object_files} "{build.path}/{archive_file}"
              ''}
              PLATFORM

              # Run suites separately: the upstream shell loop can hide an
              # earlier failure behind the exit status of the final suite.
              cd "$kaleidoscope"
              make prepare-virtual BOARD_HARDWARE_PATH="$BOARD_HARDWARE_PATH"
              cmake -S testing/googletest -B testing/googletest/build \
                -DCMAKE_MAKE_PROGRAM=${pkgs.gnumake}/bin/make \
                -DCMAKE_CXX_FLAGS=-Wno-error=deprecated-copy \
                -DPYTHON_EXECUTABLE=${python}/bin/python3
              mapfile -t suites < <(find "$kaleidoscope/$selection" -name sketch.ino -printf '%h\n' | sort)
              if [[ ''${#suites[@]} -eq 0 ]]; then
                echo "No simulator suites found in $selection." >&2
                exit 1
              fi
              status=0
              passed=0
              failed=0
              for suite in "''${suites[@]}"; do
                log="$work/$(echo "''${suite#"$kaleidoscope/"}" | tr / _).log"
                if ! (make -C tests "$suite" BOARD_HARDWARE_PATH="$BOARD_HARDWARE_PATH" &&
                      make -C tests "$suite+run" BOARD_HARDWARE_PATH="$BOARD_HARDWARE_PATH") 2>&1 | tee "$log"; then
                  status=1
                  failed=$((failed + 1))
                else
                  passed=$((passed + 1))
                fi
              done
              echo "Simulator suites: $passed passed, $failed failed."
              echo "Simulator sources, logs and artifacts: $work"
              exit "$status"
            '';
          };
          devBuild = pkgs.writeShellApplication {
            name = "sonsei-build";
            runtimeInputs = buildTools ++ [ pkgs.git ];
            text = ''
              if [[ ! -f NeuronWireless_sonsei/build/Makefile ]]; then
                echo "Run sonsei-build from the sonsei-ploverhid repository root." >&2
                exit 1
              fi
              ./scripts/apply-patches.sh apply
              make -C NeuronWireless_sonsei/build -j"''${NIX_BUILD_CORES:-1}" "$@" release \
                MODE_RELEASE_DIR_NAME=nix-dev \
                SDK_NRF5_SDK_ROOT_DIR=${sdk}/nRF5_SDK_17.1.0_ddde560/ \
                SHELL=${pkgs.bash}/bin/bash
              mkdir -p build/bazecor
              install -m644 NeuronWireless_sonsei/build/nix-dev/NeuronWireless_sonsei_sealed.bin build/bazecor/Wireless_neuron.bin
              install -m644 ${keyscanner} build/bazecor/keyscanner.bin
              python NeuronWireless_sonsei/tests/verify_descriptors.py NeuronWireless_sonsei/build/nix-dev/obj/hid_report_descriptor.o
              echo "Bazecor firmware folder: $PWD/build/bazecor"
            '';
          };
          firmware = pkgs.stdenvNoCC.mkDerivation {
            pname = "sonsei-firmware";
            version = "1.2.0-ploverhid";

            # Use path:. so local, recursively initialized submodules are included.
            # Never reuse host SDK symlinks, Git metadata or previous build outputs.
            src = pkgs.lib.cleanSourceWith {
              src = ./.;
              filter = path: type:
                let
                  rel = pkgs.lib.removePrefix (toString ./. + "/") (toString path);
                  base = baseNameOf path;
                in
                  !(builtins.elem base [ ".git" ".DS_Store" "result" ])
                  && !pkgs.lib.hasPrefix "build/" rel
                  && rel != "build"
                  && !pkgs.lib.hasPrefix "Bazecor/" rel
                  && rel != "Bazecor"
                  && !pkgs.lib.hasPrefix "patches/Bazecor/" rel
                  && rel != "patches/Bazecor"
                  && rel != "NeuronWireless_sonsei/libraries/SDK"
                  && (!pkgs.lib.hasPrefix "NeuronWireless_sonsei/build/" rel
                    || builtins.elem rel [
                      "NeuronWireless_sonsei/build/.gitignore"
                      "NeuronWireless_sonsei/build/Makefile"
                      "NeuronWireless_sonsei/build/MakeDefsBsp.mk"
                      "NeuronWireless_sonsei/build/firmwareSealCreator.py"
                      "NeuronWireless_sonsei/build/init"
                      "NeuronWireless_sonsei/build/platform"
                    ]
                    || pkgs.lib.hasPrefix "NeuronWireless_sonsei/build/init/" rel
                    || pkgs.lib.hasPrefix "NeuronWireless_sonsei/build/platform/" rel);
            };

            nativeBuildInputs = buildTools;
            strictDeps = true;
            dontConfigure = true;
            dontFixup = true;
            enableParallelBuilding = true;

            postUnpack = ''
              mkdir -p "$sourceRoot/NeuronWireless_sonsei/libraries/SDK"
              ln -s ${sdk}/nRF5_SDK_17.1.0_ddde560 "$sourceRoot/NeuronWireless_sonsei/libraries/SDK/nRF5_SDK_17.1.0_ddde560"
            '';

            patchPhase = ''
              runHook prePatch
              test -f NeuronWireless_sonsei/libraries/Arduino/build/MakeArduinoNRF52840.mk || {
                echo "Missing libraries: initialize recursive submodules and build with nix build path:." >&2
                exit 1
              }

              apply_dir() {
                local target_dir="$1"
                local patch_dir="$2"
                shopt -s nullglob
                for p in "$patch_dir"/*.patch; do
                  if patch -d "$target_dir" -p1 -R --dry-run --silent < "$p" >/dev/null 2>&1; then
                    echo "Patch already applied: $p"
                  else
                    echo "Applying $p -> $target_dir"
                    patch -d "$target_dir" -p1 --batch --forward < "$p"
                  fi
                done
                shopt -u nullglob
              }

              apply_dir NeuronWireless_sonsei patches/NeuronWireless_sonsei
              apply_dir NeuronWireless_sonsei/libraries patches/libraries
              apply_dir NeuronWireless_sonsei/libraries/Ble_composite_dev patches/libraries/Ble_composite_dev
              apply_dir NeuronWireless_sonsei/libraries/kaleidoscope_adapter patches/libraries/kaleidoscope_adapter
              apply_dir NeuronWireless_sonsei/libraries/kaleidoscope_adapter/kaleidoscope patches/libraries/kaleidoscope_adapter/kaleidoscope

              substituteInPlace NeuronWireless_sonsei/build/platform/MakeRulesCommon.mk \
                --replace-fail 'SHELL = /bin/bash' 'SHELL = ${pkgs.bash}/bin/bash'
              runHook postPatch
            '';

            buildPhase = ''
              runHook preBuild
              make -C NeuronWireless_sonsei/build -j"$NIX_BUILD_CORES" release MODE_RELEASE_DIR_NAME=nix-release
              runHook postBuild
            '';

            installPhase = ''
              runHook preInstall
              mkdir -p "$out"
              install -m644 NeuronWireless_sonsei/build/nix-release/NeuronWireless_sonsei_sealed.bin "$out/Wireless_neuron.bin"
              install -m644 ${keyscanner} "$out/keyscanner.bin"
              runHook postInstall
            '';

            doInstallCheck = true;
            installCheckPhase = ''
              runHook preInstallCheck
              python NeuronWireless_sonsei/tests/verify_descriptors.py NeuronWireless_sonsei/build/nix-release/obj/hid_report_descriptor.o
              runHook postInstallCheck
            '';
          };
        in {
          packages = {
            default = bazecorRun;
            bazecor = bazecorRun;
            bazecor-run = bazecorRun;
            build = bazecorBuild;
            bazecor-build = bazecorBuild;
            test = bazecorTest;
            bazecor-test = bazecorTest;
            sonsei = firmware;
            sonsei-tests = simulatorTest;
            simulator-tests = simulatorTest;
            inherit keyscanner;
          };
          apps = {
            default = {
              type = "app";
              program = "${bazecorRun}/bin/bazecor-run";
            };
            bazecor = {
              type = "app";
              program = "${bazecorRun}/bin/bazecor-run";
            };
            bazecor-run = {
              type = "app";
              program = "${bazecorRun}/bin/bazecor-run";
            };
            build = {
              type = "app";
              program = "${bazecorBuild}/bin/bazecor-build";
            };
            bazecor-build = {
              type = "app";
              program = "${bazecorBuild}/bin/bazecor-build";
            };
            test = {
              type = "app";
              program = "${bazecorTest}/bin/bazecor-test";
            };
            bazecor-test = {
              type = "app";
              program = "${bazecorTest}/bin/bazecor-test";
            };
            sonsei-tests = {
              type = "app";
              program = "${simulatorTest}/bin/sonsei-test";
            };
            simulator-tests = {
              type = "app";
              program = "${simulatorTest}/bin/sonsei-test";
            };
          };
          devShells.default = pkgs.mkShellNoCC {
            packages = buildTools ++ testTools ++ bazecorTools ++ [
              devBuild simulatorTest bazecorRun bazecorBuild bazecorTest
            ];
          };
        };
    in {
      packages = forAllSystems (system: (environmentFor system).packages);
      apps = forAllSystems (system: (environmentFor system).apps);
      devShells = forAllSystems (system: (environmentFor system).devShells);
      checks = forAllSystems (system: { firmware = self.packages.${system}.sonsei; });
    };
}
