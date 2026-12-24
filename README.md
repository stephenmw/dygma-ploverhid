# dygma-ploverhid

Patch repository for adding PloverHID (Steno) support to Dygma's Bazecor and `NeuronWireless_sonsei` firmware without maintaining forks of every nested submodule.

## Structure

- `NeuronWireless_sonsei/` — Git submodule pointing to upstream `Dygmalab/NeuronWireless_sonsei` (which recursively pulls all upstream Dygmalab firmware submodules).
- `Bazecor/` — Git submodule pointing to upstream `Dygmalab/Bazecor`.
- `patches/` — Minimal PloverHID patches organized by target repository path:
  - `patches/NeuronWireless_sonsei/0001-ploverhid-support.patch`
  - `patches/libraries/0001-ploverhid-plugin.patch`
  - `patches/libraries/Ble_composite_dev/0001-ploverhid-ble-reports.patch`
  - `patches/libraries/kaleidoscope_adapter/0001-register-ploverhid.patch`
  - `patches/libraries/kaleidoscope_adapter/kaleidoscope/0001-bypass-tap-hold-queues.patch`
  - `patches/Bazecor/0001-ploverhid-support.patch`
- `scripts/apply-patches.sh` — Apply, check, or reset patches across all submodules.

## Usage

Initialize the upstream submodule tree:

```sh
git submodule update --init --recursive
```

Apply all PloverHID patches:

```sh
./scripts/apply-patches.sh apply
```

Check patch status or reset back to clean upstream:

```sh
./scripts/apply-patches.sh status
./scripts/apply-patches.sh reset
```

## Building & Running with Nix

### Bazecor (Default)

All Bazecor commands stage a patched copy into `build/bazecor-work/` (keeping the `Bazecor/` submodule untouched) and reuse `node_modules` across runs:

```sh
nix run path:.                  # stage, patch, and launch Bazecor
nix run path:.#build            # package Bazecor app into build/bazecor-work/out/
nix run path:.#build -- --make  # build distributable installer (DMG/ZIP/AppImage)
nix run path:.#test             # run Bazecor's Vitest suite (including PloverHID tests)
```

Inside `nix develop path:.`, the same commands are available as `bazecor-run`, `bazecor-build`, and `bazecor-test`.

### Sonsei Firmware

For a clean sandboxed firmware build (applies `patches/` automatically without dirtying `NeuronWireless_sonsei/`):

```sh
nix build path:.#sonsei
```

Select the resulting `result` folder in Bazecor's custom firmware dialog (contains `Wireless_neuron.bin` and the official `keyscanner.bin`).

For incremental local development:

```sh
nix develop path:.
sonsei-build
```

`sonsei-build` ensures patches are applied, compiles into `NeuronWireless_sonsei/build/nix-dev`, verifies HID descriptors, and writes Bazecor outputs to `build/bazecor`. To run the vendored Kaleidoscope simulator tests, use `sonsei-test [tests/path]` or `nix run path:.#sonsei-tests`.

## Upgrading Upstream Firmware

1. Reset any applied patches: `./scripts/apply-patches.sh reset`
2. Fetch and checkout the new upstream release inside `NeuronWireless_sonsei/` and run `git submodule update --init --recursive`.
3. Test patch compatibility: `./scripts/apply-patches.sh check`
4. Apply patches (`./scripts/apply-patches.sh apply`), resolve any conflicts, and refresh affected `.patch` files.
