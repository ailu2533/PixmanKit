#include <pixman.h>

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static uint32_t
xorshift32 (uint32_t *state)
{
    uint32_t x = *state;
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    *state = x;
    return x;
}

static const char *
state_tag_for_region (const pixman_region32_t *region)
{
    if (region->data == NULL)
        return "singleInline";

    if (region->data->size == 0)
        return "emptyData";

    return "heapData";
}

int
main (int argc,
      char **argv)
{
    int case_count = 80;
    int steps_per_case = 64;
    uint32_t seed = 9487231u;

    for (int i = 1; i < argc; ++i)
    {
        if (strcmp (argv[i], "--cases") == 0)
        {
            if (++i >= argc)
            {
                fprintf (stderr, "missing value for --cases\n");
                return 1;
            }
            case_count = atoi (argv[i]);
        }
        else if (strcmp (argv[i], "--steps") == 0)
        {
            if (++i >= argc)
            {
                fprintf (stderr, "missing value for --steps\n");
                return 1;
            }
            steps_per_case = atoi (argv[i]);
        }
        else if (strcmp (argv[i], "--seed") == 0)
        {
            if (++i >= argc)
            {
                fprintf (stderr, "missing value for --seed\n");
                return 1;
            }
            seed = (uint32_t)strtoul (argv[i], NULL, 10);
        }
        else if (strcmp (argv[i], "--help") == 0 || strcmp (argv[i], "-h") == 0)
        {
            printf ("Usage: dirty_union_step_oracle [--cases N] [--steps N] [--seed U32]\n");
            return 0;
        }
        else
        {
            fprintf (stderr, "unknown argument: %s\n", argv[i]);
            return 1;
        }
    }

    if (case_count <= 0 || steps_per_case <= 0)
    {
        fprintf (stderr, "--cases and --steps must be > 0\n");
        return 1;
    }

    printf ("{\n");
    printf ("  \"version\": 1,\n");
    printf ("  \"generator\": \"dirty_union_step_oracle.c\",\n");
    printf ("  \"cases\": [\n");

    for (int case_index = 0; case_index < case_count; ++case_index)
    {
        pixman_region32_t region;
        pixman_region32_init (&region);

        printf ("    {\n");
        printf ("      \"name\": \"step_case_%03d\",\n", case_index);
        printf ("      \"steps\": [\n");

        for (int step_index = 0; step_index < steps_per_case; ++step_index)
        {
            int32_t x = (int32_t)(xorshift32 (&seed) % 4096u) - 2048;
            int32_t y = (int32_t)(xorshift32 (&seed) % 4096u) - 2048;
            uint32_t width = xorshift32 (&seed) % 128u;
            uint32_t height = xorshift32 (&seed) % 128u;

            if ((xorshift32 (&seed) % 19u) == 0u)
                width = 0;
            if ((xorshift32 (&seed) % 23u) == 0u)
                height = 0;

            /* Deliberately create overflow-prone dimensions sometimes. */
            if ((xorshift32 (&seed) % 31u) == 0u)
                width = 0xFFFF0000u | (xorshift32 (&seed) & 0xFFFFu);
            if ((xorshift32 (&seed) % 37u) == 0u)
                height = 0xFFFF0000u | (xorshift32 (&seed) & 0xFFFFu);

            pixman_region32_union_rect (&region, &region, x, y, width, height);

            int n_rects = 0;
            pixman_box32_t *rects = pixman_region32_rectangles (&region, &n_rects);
            pixman_box32_t *extents = pixman_region32_extents (&region);
            const char *state_tag = state_tag_for_region (&region);

            printf ("        {\n");
            printf ("          \"input\": {\"x\": %d, \"y\": %d, \"width\": %u, \"height\": %u},\n", x, y, width, height);
            printf ("          \"output\": {\n");
            printf ("            \"state\": \"%s\",\n", state_tag);

            if (n_rects > 0 && extents)
            {
                printf ("            \"extents\": {\"x1\": %d, \"y1\": %d, \"x2\": %d, \"y2\": %d},\n",
                        extents->x1,
                        extents->y1,
                        extents->x2,
                        extents->y2);
            }
            else
            {
                printf ("            \"extents\": null,\n");
            }

            printf ("            \"rects\": [\n");
            for (int rect_index = 0; rect_index < n_rects; ++rect_index)
            {
                pixman_box32_t box = rects[rect_index];
                printf ("              {\"x1\": %d, \"y1\": %d, \"x2\": %d, \"y2\": %d}%s\n",
                        box.x1,
                        box.y1,
                        box.x2,
                        box.y2,
                        rect_index + 1 < n_rects ? "," : "");
            }
            printf ("            ]\n");
            printf ("          }\n");
            printf ("        }%s\n", step_index + 1 < steps_per_case ? "," : "");
        }

        printf ("      ]\n");
        printf ("    }%s\n", case_index + 1 < case_count ? "," : "");

        pixman_region32_fini (&region);
    }

    printf ("  ]\n");
    printf ("}\n");

    return 0;
}
