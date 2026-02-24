#include "dirty_region_bridge.h"

#include <pixman.h>

#include <stdlib.h>

struct pk_dirty_region32
{
    pixman_region32_t region;
    bool forced_broken;
};

static void
pk_dirty_region32_mark_broken (pk_dirty_region32_t *region)
{
    if (!region)
        return;

    region->forced_broken = true;
    pixman_region32_fini (&region->region);
    pixman_region32_init (&region->region);
}

pk_dirty_region32_t *
pk_dirty_region32_create (void)
{
    pk_dirty_region32_t *region = calloc (1, sizeof (*region));
    if (!region)
        return NULL;

    pixman_region32_init (&region->region);
    region->forced_broken = false;
    return region;
}

void
pk_dirty_region32_destroy (pk_dirty_region32_t *region)
{
    if (!region)
        return;

    pixman_region32_fini (&region->region);
    free (region);
}

void
pk_dirty_region32_reset (pk_dirty_region32_t *region)
{
    if (!region)
        return;

    region->forced_broken = false;
    pixman_region32_fini (&region->region);
    pixman_region32_init (&region->region);
}

void
pk_dirty_region32_force_broken (pk_dirty_region32_t *region)
{
    pk_dirty_region32_mark_broken (region);
}

bool
pk_dirty_region32_add_rect (pk_dirty_region32_t *region,
                            int32_t             x,
                            int32_t             y,
                            uint32_t            width,
                            uint32_t            height)
{
    if (!region || region->forced_broken)
        return false;

    if (!pixman_region32_union_rect (&region->region, &region->region, x, y, width, height))
    {
        pk_dirty_region32_mark_broken (region);
        return false;
    }

    return true;
}

bool
pk_dirty_region32_add_box (pk_dirty_region32_t *region,
                           pk_box32_t           box)
{
    if (!region || region->forced_broken)
        return false;

    if (box.x1 >= box.x2 || box.y1 >= box.y2)
        return true;

    pixman_box32_t extents = {
        .x1 = box.x1,
        .y1 = box.y1,
        .x2 = box.x2,
        .y2 = box.y2,
    };

    pixman_region32_t single;
    pixman_region32_init_with_extents (&single, &extents);

    const bool ok = pixman_region32_union (&region->region, &region->region, &single);

    pixman_region32_fini (&single);

    if (!ok)
    {
        pk_dirty_region32_mark_broken (region);
        return false;
    }

    return true;
}

int32_t
pk_dirty_region32_rect_count (const pk_dirty_region32_t *region)
{
    if (!region || region->forced_broken)
        return 0;

    return (int32_t)pixman_region32_n_rects (&region->region);
}

const pk_box32_t *
pk_dirty_region32_rectangles (const pk_dirty_region32_t *region)
{
    if (!region || region->forced_broken)
        return NULL;

    int n_rects = 0;
    pixman_box32_t *boxes = pixman_region32_rectangles (&region->region, &n_rects);
    if (!boxes || n_rects <= 0)
        return NULL;

    return (const pk_box32_t *)boxes;
}

bool
pk_dirty_region32_extents (const pk_dirty_region32_t *region,
                           pk_box32_t                *out_extents)
{
    if (!region || !out_extents || region->forced_broken)
        return false;

    if (pixman_region32_n_rects (&region->region) <= 0)
        return false;

    pixman_box32_t *extents = pixman_region32_extents (&region->region);
    if (!extents)
        return false;

    out_extents->x1 = extents->x1;
    out_extents->y1 = extents->y1;
    out_extents->x2 = extents->x2;
    out_extents->y2 = extents->y2;

    return true;
}

PKRegionStateTag
pk_dirty_region32_state_tag (const pk_dirty_region32_t *region)
{
    if (!region)
        return PK_REGION_STATE_EMPTY_DATA;

    if (region->forced_broken)
        return PK_REGION_STATE_BROKEN_DATA;

    if (region->region.data == NULL)
        return PK_REGION_STATE_SINGLE_INLINE;

    if (region->region.data->size == 0)
        return PK_REGION_STATE_EMPTY_DATA;

    return PK_REGION_STATE_HEAP_DATA;
}
