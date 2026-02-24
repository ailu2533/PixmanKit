# Dirty Region Runtime: Swift API + Pixman C Backend

Runtime backend is now C-only: `DirtyRegion32Accumulator` keeps Swifty public APIs, and delegates union logic to vendored `pixman-region32` (`pixman-0.46.4`).

## Source of truth

- Pixman source: `pixman/pixman` (git submodule)
- Pinned tag: `pixman-0.46.4`
- Runtime C core compile unit: `Sources/CPixmanRegion32Vendor/pixman_region32_vendor.c`
- Swift bridge module: `Sources/CPixmanDirtyBridge/`

## Architecture

- `CPixmanRegion32Vendor`
  - Compiles vendored `pixman-region32.c` (includes `pixman-region.c` internally).
  - Provides `_pixman_log_error/_pixman_log_warning` stubs.
  - Ships fixed `pixman-version.h` for SPM builds.
- `CPixmanDirtyBridge`
  - Exposes stable internal C API (`dirty_region_bridge.h`) for Swift.
  - Owns region handle lifecycle and debug-only forced-broken state.
- `PixmanKit`
  - `Region32Storage` uses C handle, keeps lazy cache for `extents/withRects/snapshot`.
  - Public API remains unchanged.

## State semantics

`_debugStateTag` maps as follows:

- `singleInline`: `region.data == NULL`
- `emptyData`: `region.data != NULL && region.data->size == 0`
- `heapData`: heap-backed data with `size > 0`
- `brokenData`: bridge-internal sticky forced-broken marker (debug/test only)

## Validation checklist

Run in release mode:

- `swift test -c release`
- `scripts/compare_dirty_union_perf.sh --mode quick --no-fail`
- `scripts/compare_dirty_union_perf.sh --mode full --no-fail`

## Submodule bootstrap

If pixman source is missing:

- `git submodule update --init --recursive`
