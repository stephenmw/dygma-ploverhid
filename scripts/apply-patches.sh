#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PATCHES_DIR="$REPO_ROOT/patches"

# Ordered list of "target_repo_relpath:patch_dir_relpath"
# target_repo_relpath is relative to REPO_ROOT
TARGETS=(
  "NeuronWireless_sonsei:NeuronWireless_sonsei"
  "NeuronWireless_sonsei/libraries:libraries"
  "NeuronWireless_sonsei/libraries/Ble_composite_dev:libraries/Ble_composite_dev"
  "NeuronWireless_sonsei/libraries/kaleidoscope_adapter:libraries/kaleidoscope_adapter"
  "NeuronWireless_sonsei/libraries/kaleidoscope_adapter/kaleidoscope:libraries/kaleidoscope_adapter/kaleidoscope"
  "Bazecor:Bazecor"
)

usage() {
  cat <<EOF
Usage: $(basename "$0") <command>

Commands:
  apply   Apply all PloverHID patches to NeuronWireless_sonsei (and submodules) and Bazecor
  check   Dry-run check whether all patches apply cleanly
  reset   Discard local changes and untracked files in all submodules
  status  Report whether each patch is applied, ready to apply, or conflicted
EOF
}

cmd_apply() {
  local target_rel patch_rel target_dir patch_dir patch_file
  for entry in "${TARGETS[@]}"; do
    target_rel="${entry%%:*}"
    patch_rel="${entry#*:}"
    target_dir="$REPO_ROOT/$target_rel"
    patch_dir="$PATCHES_DIR/$patch_rel"

    if [[ ! -d "$target_dir" ]]; then
      echo "ERROR: Missing target directory: $target_dir (run: git submodule update --init --recursive)" >&2
      exit 1
    fi

    shopt -s nullglob
    for patch_file in "$patch_dir"/*.patch; do
      if git -C "$target_dir" apply --reverse --check "$patch_file" 2>/dev/null; then
        echo "[skip] Already applied: ${patch_file#"$REPO_ROOT/"}"
      else
        echo "[apply] ${patch_file#"$REPO_ROOT/"} -> $target_rel"
        git -C "$target_dir" apply "$patch_file"
      fi
    done
    shopt -u nullglob
  done
}

cmd_check() {
  local failed=0 target_rel patch_rel target_dir patch_dir patch_file
  for entry in "${TARGETS[@]}"; do
    target_rel="${entry%%:*}"
    patch_rel="${entry#*:}"
    target_dir="$REPO_ROOT/$target_rel"
    patch_dir="$PATCHES_DIR/$patch_rel"

    shopt -s nullglob
    for patch_file in "$patch_dir"/*.patch; do
      if git -C "$target_dir" apply --check "$patch_file" 2>/dev/null; then
        echo "[ok]    Ready to apply: ${patch_file#"$REPO_ROOT/"}"
      elif git -C "$target_dir" apply --reverse --check "$patch_file" 2>/dev/null; then
        echo "[ok]    Already applied: ${patch_file#"$REPO_ROOT/"}"
      else
        echo "[FAIL]  Conflict: ${patch_file#"$REPO_ROOT/"}" >&2
        git -C "$target_dir" apply --check "$patch_file" || true
        failed=1
      fi
    done
    shopt -u nullglob
  done
  return "$failed"
}

cmd_status() {
  cmd_check
}

cmd_reset() {
  echo "[reset] Resetting NeuronWireless_sonsei, its nested submodules, and Bazecor..."
  git -C "$REPO_ROOT/NeuronWireless_sonsei" reset --hard
  git -C "$REPO_ROOT/NeuronWireless_sonsei" clean -fd
  git -C "$REPO_ROOT/NeuronWireless_sonsei" submodule foreach --recursive 'git reset --hard && git clean -fd'
  git -C "$REPO_ROOT/Bazecor" reset --hard
  git -C "$REPO_ROOT/Bazecor" clean -fd
}

case "${1:-}" in
  apply)  cmd_apply ;;
  check)  cmd_check ;;
  reset)  cmd_reset ;;
  status) cmd_status ;;
  *)      usage; exit 1 ;;
esac
