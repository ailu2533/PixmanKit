#ifndef DIRTY_REGION_BRIDGE_H
#define DIRTY_REGION_BRIDGE_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct pk_dirty_region32 pk_dirty_region32_t;

typedef struct pk_box32
{
    int32_t x1;
    int32_t y1;
    int32_t x2;
    int32_t y2;
} pk_box32_t;

typedef enum PKRegionStateTag
{
    PK_REGION_STATE_SINGLE_INLINE = 0,
    PK_REGION_STATE_EMPTY_DATA = 1,
    PK_REGION_STATE_HEAP_DATA = 2,
    PK_REGION_STATE_BROKEN_DATA = 3,
} PKRegionStateTag;

pk_dirty_region32_t *
pk_dirty_region32_create (void);

void
pk_dirty_region32_destroy (pk_dirty_region32_t *region);

void
pk_dirty_region32_reset (pk_dirty_region32_t *region);

void
pk_dirty_region32_force_broken (pk_dirty_region32_t *region);

bool
pk_dirty_region32_add_rect (pk_dirty_region32_t *region,
                            int32_t             x,
                            int32_t             y,
                            uint32_t            width,
                            uint32_t            height);

bool
pk_dirty_region32_add_box (pk_dirty_region32_t *region,
                           pk_box32_t           box);

int32_t
pk_dirty_region32_rect_count (const pk_dirty_region32_t *region);

const pk_box32_t *
pk_dirty_region32_rectangles (const pk_dirty_region32_t *region);

bool
pk_dirty_region32_extents (const pk_dirty_region32_t *region,
                           pk_box32_t                *out_extents);

PKRegionStateTag
pk_dirty_region32_state_tag (const pk_dirty_region32_t *region);

#ifdef __cplusplus
}
#endif

#endif
