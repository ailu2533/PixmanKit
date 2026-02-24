#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_PATH="$ROOT_DIR/Tests/PixmanKitTests/Fixtures/dirty_union_step_oracle_v1.json"
CASES=80
STEPS=64
SEED=9487231

while [[ $# -gt 0 ]]; do
  case "$1" in
    --output)
      OUT_PATH="$2"
      shift 2
      ;;
    --cases)
      CASES="$2"
      shift 2
      ;;
    --steps)
      STEPS="$2"
      shift 2
      ;;
    --seed)
      SEED="$2"
      shift 2
      ;;
    --help|-h)
      cat <<USAGE
Usage: scripts/gen_dirty_union_step_fixture.sh [--output <path>] [--cases <n>] [--steps <n>] [--seed <u32>]
USAGE
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      exit 1
      ;;
  esac
done

PIXMAN_SRC_DIR="$ROOT_DIR/pixman/pixman"
PIXMAN_BUILD_DIR="$PIXMAN_SRC_DIR/builddir-dirty-o3"

if [[ ! -d "$PIXMAN_SRC_DIR" ]]; then
  echo "pixman source directory not found: $PIXMAN_SRC_DIR" >&2
  echo "hint: git submodule update --init --recursive" >&2
  exit 1
fi

if [[ -f "$PIXMAN_BUILD_DIR/build.ninja" ]]; then
  meson setup "$PIXMAN_BUILD_DIR" "$PIXMAN_SRC_DIR" --reconfigure \
    -Ddefault_library=shared \
    -Dgtk=disabled \
    --buildtype=release >/dev/null
else
  meson setup "$PIXMAN_BUILD_DIR" "$PIXMAN_SRC_DIR" \
    -Ddefault_library=shared \
    -Dgtk=disabled \
    --buildtype=release >/dev/null
fi

meson compile -C "$PIXMAN_BUILD_DIR" >/dev/null

mkdir -p "$ROOT_DIR/.build/tools"
GEN_BIN="$ROOT_DIR/.build/tools/dirty_union_step_oracle"

cc -O3 -DNDEBUG -std=c11 \
  "$ROOT_DIR/Benchmarks/C/dirty_union_step_oracle.c" \
  -I"$PIXMAN_SRC_DIR/pixman" \
  -I"$PIXMAN_BUILD_DIR/pixman" \
  -L"$PIXMAN_BUILD_DIR/pixman" \
  -lpixman-1 \
  -Wl,-rpath,"$PIXMAN_BUILD_DIR/pixman" \
  -o "$GEN_BIN"

mkdir -p "$(dirname "$OUT_PATH")"
"$GEN_BIN" --cases "$CASES" --steps "$STEPS" --seed "$SEED" > "$OUT_PATH"

echo "Wrote step fixture to $OUT_PATH"
