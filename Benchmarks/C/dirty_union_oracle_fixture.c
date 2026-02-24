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

int
main (int argc,
      char **argv)
{
    int case_count = 64;
    int max_rects = 48;
    uint32_t seed = 0xC0FFEEu;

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
        else if (strcmp (argv[i], "--max-rects") == 0)
        {
            if (++i >= argc)
            {
                fprintf (stderr, "missing value for --max-rects\n");
                return 1;
            }
            max_rects = atoi (argv[i]);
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
            printf ("Usage: dirty_union_oracle_fixture [--cases N] [--max-rects N] [--seed U32]\n");
            return 0;
        }
        else
        {
            fprintf (stderr, "unknown argument: %s\n", argv[i]);
            return 1;
        }
    }

    if (case_count <= 0 || max_rects <= 0)
    {
        fprintf (stderr, "--cases and --max-rects must be > 0\n");
        return 1;
    }

    printf ("{\n");
    printf ("  \"version\": 1,\n");
    printf ("  \"generator\": \"dirty_union_oracle_fixture.c\",\n");
    printf ("  \"cases\": [\n");

    for (int case_index = 0; case_index < case_count; ++case_index)
    {
        int rect_count = 1 + (int)(xorshift32 (&seed) % (uint32_t)max_rects);

        int32_t *x = malloc ((size_t)rect_count * sizeof (*x));
        int32_t *y = malloc ((size_t)rect_count * sizeof (*y));
        uint32_t *w = malloc ((size_t)rect_count * sizeof (*w));
        uint32_t *h = malloc ((size_t)rect_count * sizeof (*h));

        if (!x || !y || !w || !h)
        {
            fprintf (stderr, "allocation failure\n");
            free (x);
            free (y);
            free (w);
            free (h);
            return 1;
        }

        pixman_region32_t region;
        pixman_region32_init (&region);

        for (int i = 0; i < rect_count; ++i)
        {
            x[i] = (int32_t)(xorshift32 (&seed) % 3072u) - 1536;
            y[i] = (int32_t)(xorshift32 (&seed) % 3072u) - 1536;
            w[i] = (uint32_t)(xorshift32 (&seed) % 96u);
            h[i] = (uint32_t)(xorshift32 (&seed) % 96u);

            pixman_region32_union_rect (&region, &region, x[i], y[i], w[i], h[i]);
        }

        int out_count = 0;
        pixman_box32_t *out_rects = pixman_region32_rectangles (&region, &out_count);
        pixman_box32_t *extents = pixman_region32_extents (&region);

        printf ("    {\n");
        printf ("      \"name\": \"case_%03d\",\n", case_index);
        printf ("      \"inputs\": [\n");

        for (int i = 0; i < rect_count; ++i)
        {
            printf (
                "        {\"x\": %d, \"y\": %d, \"width\": %u, \"height\": %u}%s\n",
                x[i],
                y[i],
                w[i],
                h[i],
                i + 1 < rect_count ? "," : ""
            );
        }

        printf ("      ],\n");
        printf ("      \"output\": {\n");

        if (out_count > 0 && extents)
        {
            printf (
                "        \"extents\": {\"x1\": %d, \"y1\": %d, \"x2\": %d, \"y2\": %d},\n",
                extents->x1,
                extents->y1,
                extents->x2,
                extents->y2
            );
        }
        else
        {
            printf ("        \"extents\": null,\n");
        }

        printf ("        \"rects\": [\n");
        for (int i = 0; i < out_count; ++i)
        {
            pixman_box32_t box = out_rects[i];
            printf (
                "          {\"x1\": %d, \"y1\": %d, \"x2\": %d, \"y2\": %d}%s\n",
                box.x1,
                box.y1,
                box.x2,
                box.y2,
                i + 1 < out_count ? "," : ""
            );
        }
        printf ("        ]\n");
        printf ("      }\n");
        printf ("    }%s\n", case_index + 1 < case_count ? "," : "");

        pixman_region32_fini (&region);
        free (x);
        free (y);
        free (w);
        free (h);
    }

    printf ("  ]\n");
    printf ("}\n");
    return 0;
}
