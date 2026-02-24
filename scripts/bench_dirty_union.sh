#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODE="quick"
WORKLOAD_PATH="$ROOT_DIR/Benchmarks/workloads/dirty_union_v1.bin"
BUILD_ONLY="false"
DIAGNOSTIC="false"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --mode)
      MODE="$2"
      shift 2
      ;;
    --workload)
      WORKLOAD_PATH="$2"
      shift 2
      ;;
    --build-only)
      BUILD_ONLY="true"
      shift
      ;;
    --diagnostic)
      DIAGNOSTIC="true"
      shift
      ;;
    --help|-h)
      cat <<USAGE
Usage: scripts/bench_dirty_union.sh [--mode quick|full] [--workload <path>] [--build-only] [--diagnostic]
USAGE
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      exit 1
      ;;
  esac
done

if [[ "$MODE" != "quick" && "$MODE" != "full" ]]; then
  echo "--mode must be quick or full" >&2
  exit 1
fi

if [[ ! -f "$WORKLOAD_PATH" ]]; then
  echo "Workload not found at $WORKLOAD_PATH, generating default workload..."
  swift "$ROOT_DIR/scripts/gen_dirty_union_workload.swift" --output "$WORKLOAD_PATH"
fi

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
C_BENCH_BIN="$ROOT_DIR/.build/tools/dirty_union_bench_c"

cc -O3 -DNDEBUG -std=c11 \
  "$ROOT_DIR/Benchmarks/C/dirty_union_bench.c" \
  -I"$PIXMAN_SRC_DIR/pixman" \
  -I"$PIXMAN_BUILD_DIR/pixman" \
  -L"$PIXMAN_BUILD_DIR/pixman" \
  -lpixman-1 \
  -Wl,-rpath,"$PIXMAN_BUILD_DIR/pixman" \
  -o "$C_BENCH_BIN"

if [[ "$BUILD_ONLY" == "true" ]]; then
  echo "Built $C_BENCH_BIN"
  exit 0
fi

if [[ "$DIAGNOSTIC" == "true" ]]; then
  "$C_BENCH_BIN" --workload "$WORKLOAD_PATH" --mode "$MODE" --diagnostic
else
  "$C_BENCH_BIN" --workload "$WORKLOAD_PATH" --mode "$MODE"
fi
