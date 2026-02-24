#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODE="quick"
WORKLOAD_PATH="$ROOT_DIR/Benchmarks/workloads/dirty_union_v1.bin"
NO_FAIL="false"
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
    --no-fail)
      NO_FAIL="true"
      shift
      ;;
    --diagnostic)
      DIAGNOSTIC="true"
      shift
      ;;
    --help|-h)
      cat <<USAGE
Usage: scripts/compare_dirty_union_perf.sh [--mode quick|full] [--workload <path>] [--no-fail] [--diagnostic]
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
  swift "$ROOT_DIR/scripts/gen_dirty_union_workload.swift" --output "$WORKLOAD_PATH"
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

C_LOG="$TMP_DIR/c_bench.log"
SWIFT_LOG="$TMP_DIR/swift_bench.log"

if [[ "$DIAGNOSTIC" == "true" ]]; then
  "$ROOT_DIR/scripts/bench_dirty_union.sh" --mode "$MODE" --workload "$WORKLOAD_PATH" --diagnostic > "$C_LOG"
  swift run -c release PixmanKitDirtyUnionBench --mode "$MODE" --workload "$WORKLOAD_PATH" --diagnostic > "$SWIFT_LOG"
else
  "$ROOT_DIR/scripts/bench_dirty_union.sh" --mode "$MODE" --workload "$WORKLOAD_PATH" > "$C_LOG"
  swift run -c release PixmanKitDirtyUnionBench --mode "$MODE" --workload "$WORKLOAD_PATH" > "$SWIFT_LOG"
fi

extract_metric() {
  local file="$1"
  local scenario="$2"
  awk -v scenario="$scenario" '
    $1 == "RESULT" {
      s = ""
      r = ""
      for (i = 1; i <= NF; i++) {
        if ($i ~ /^scenario=/) {
          s = $i
          sub(/^scenario=/, "", s)
        }
        if ($i ~ /^rects_per_sec=/) {
          r = $i
          sub(/^rects_per_sec=/, "", r)
        }
      }
      if (s == scenario) {
        print r
        exit
      }
    }
  ' "$file"
}

SCENARIOS=(S1 S2 S3)
RATIOS=()

printf "%-10s %-16s %-16s %-10s\n" "Scenario" "Swift rect/s" "C rect/s" "Ratio"
for scenario in "${SCENARIOS[@]}"; do
  swift_rps="$(extract_metric "$SWIFT_LOG" "$scenario")"
  c_rps="$(extract_metric "$C_LOG" "$scenario")"

  if [[ -z "$swift_rps" || -z "$c_rps" ]]; then
    echo "Missing benchmark data for $scenario" >&2
    echo "--- C log ---" >&2
    cat "$C_LOG" >&2
    echo "--- Swift log ---" >&2
    cat "$SWIFT_LOG" >&2
    exit 1
  fi

  ratio="$(awk -v s="$swift_rps" -v c="$c_rps" 'BEGIN { if (c == 0) print "0.0000"; else printf "%.4f", s / c }')"
  RATIOS+=("$ratio")

  printf "%-10s %-16.3f %-16.3f %-10.4f\n" "$scenario" "$swift_rps" "$c_rps" "$ratio"
done

sorted_ratios="$(printf "%s\n" "${RATIOS[@]}" | sort -g)"
P50="$(echo "$sorted_ratios" | sed -n '2p')"
MIN_RATIO="$(echo "$sorted_ratios" | sed -n '1p')"

printf "\nP50 ratio: %.4f\n" "$P50"
printf "Min ratio: %.4f\n" "$MIN_RATIO"

if [[ "$MODE" == "full" ]]; then
  full_ok="$(awk -v p50="$P50" -v min="$MIN_RATIO" 'BEGIN { if (p50 >= 0.90 && min >= 0.88) print 1; else print 0 }')"
  if [[ "$full_ok" != "1" ]]; then
    echo "FAIL: full mode threshold not met (need P50 >= 0.90 and Min >= 0.88)" >&2
    if [[ "$NO_FAIL" != "true" ]]; then
      exit 1
    fi
  fi
  if [[ "$full_ok" == "1" ]]; then
    echo "PASS: full mode threshold met"
  else
    echo "INFO: running in no-fail mode, performance mismatch reported only"
  fi
else
  quick_warn="$(awk -v p50="$P50" 'BEGIN { if (p50 < 0.85) print 1; else print 0 }')"
  if [[ "$quick_warn" == "1" ]]; then
    echo "WARN: quick mode P50 ratio below 0.85"
  else
    echo "OK: quick mode trend is healthy"
  fi
fi

if [[ "$DIAGNOSTIC" == "true" ]]; then
  echo
  echo "Diagnostic (Swift):"
  grep '^DIAG ' "$SWIFT_LOG" || true
  echo
  echo "Diagnostic (C):"
  grep '^DIAG ' "$C_LOG" || true
fi
