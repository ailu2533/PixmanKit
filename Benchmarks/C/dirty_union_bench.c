#include <pixman.h>

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

typedef struct {
    int32_t x;
    int32_t y;
    uint32_t width;
    uint32_t height;
} workload_rect_t;

typedef struct {
    char name[17];
    uint32_t frame_count;
    uint32_t rects_per_frame;
    workload_rect_t *rects;
} workload_scenario_t;

typedef struct {
    uint32_t scenario_count;
    workload_scenario_t *scenarios;
} workload_t;

static void
free_workload (workload_t *workload)
{
    if (!workload || !workload->scenarios)
        return;

    for (uint32_t i = 0; i < workload->scenario_count; ++i)
        free (workload->scenarios[i].rects);

    free (workload->scenarios);
    workload->scenarios = NULL;
    workload->scenario_count = 0;
}

static int
read_u32_le (const uint8_t *buffer,
             size_t         size,
             size_t        *offset,
             uint32_t      *out)
{
    if (*offset + 4 > size)
        return 0;

    *out =
        ((uint32_t)buffer[*offset + 0] << 0) |
        ((uint32_t)buffer[*offset + 1] << 8) |
        ((uint32_t)buffer[*offset + 2] << 16) |
        ((uint32_t)buffer[*offset + 3] << 24);

    *offset += 4;
    return 1;
}

static int
read_bytes (const uint8_t * buffer,
            size_t          size,
            size_t *        offset,
            size_t          count,
            uint8_t *       out)
{
    if (*offset + count > size)
        return 0;

    memcpy (out, buffer + *offset, count);
    *offset += count;
    return 1;
}

static int
parse_workload (const char *path,
                workload_t *workload)
{
    FILE *file = fopen (path, "rb");
    uint8_t *buffer = NULL;
    size_t size = 0;
    size_t offset = 0;

    memset (workload, 0, sizeof (*workload));

    if (!file)
    {
        fprintf (stderr, "error: failed to open workload file %s\n", path);
        return 0;
    }

    if (fseek (file, 0, SEEK_END) != 0)
    {
        fclose (file);
        fprintf (stderr, "error: failed to seek workload file\n");
        return 0;
    }

    long file_size = ftell (file);
    if (file_size <= 0)
    {
        fclose (file);
        fprintf (stderr, "error: workload file is empty\n");
        return 0;
    }

    if (fseek (file, 0, SEEK_SET) != 0)
    {
        fclose (file);
        fprintf (stderr, "error: failed to rewind workload file\n");
        return 0;
    }

    size = (size_t)file_size;
    buffer = malloc (size);
    if (!buffer)
    {
        fclose (file);
        fprintf (stderr, "error: failed to allocate workload buffer\n");
        return 0;
    }

    if (fread (buffer, 1, size, file) != size)
    {
        free (buffer);
        fclose (file);
        fprintf (stderr, "error: failed to read workload file\n");
        return 0;
    }

    fclose (file);

    uint8_t magic[8];
    if (!read_bytes (buffer, size, &offset, sizeof (magic), magic))
    {
        fprintf (stderr, "error: workload header is truncated\n");
        free (buffer);
        return 0;
    }

    if (memcmp (magic, "DRUWL001", 8) != 0)
    {
        fprintf (stderr, "error: unsupported workload magic\n");
        free (buffer);
        return 0;
    }

    if (!read_u32_le (buffer, size, &offset, &workload->scenario_count))
    {
        fprintf (stderr, "error: workload missing scenario count\n");
        free (buffer);
        return 0;
    }

    workload->scenarios = calloc (workload->scenario_count, sizeof (workload_scenario_t));
    if (!workload->scenarios)
    {
        fprintf (stderr, "error: failed to allocate scenario table\n");
        free (buffer);
        return 0;
    }

    for (uint32_t scenario_index = 0; scenario_index < workload->scenario_count; ++scenario_index)
    {
        workload_scenario_t *scenario = &workload->scenarios[scenario_index];
        uint8_t raw_name[16] = {0};

        if (!read_bytes (buffer, size, &offset, sizeof (raw_name), raw_name))
        {
            fprintf (stderr, "error: scenario header truncated\n");
            free_workload (workload);
            free (buffer);
            return 0;
        }

        for (int i = 0; i < 16; ++i)
        {
            scenario->name[i] = (char)raw_name[i];
            if (raw_name[i] == 0)
                break;
        }
        scenario->name[16] = '\0';

        if (!read_u32_le (buffer, size, &offset, &scenario->frame_count) ||
            !read_u32_le (buffer, size, &offset, &scenario->rects_per_frame))
        {
            fprintf (stderr, "error: scenario metadata truncated\n");
            free_workload (workload);
            free (buffer);
            return 0;
        }

        if (scenario->frame_count == 0 || scenario->rects_per_frame == 0)
        {
            fprintf (stderr, "error: scenario %s has invalid dimensions\n", scenario->name);
            free_workload (workload);
            free (buffer);
            return 0;
        }

        size_t rect_count = (size_t)scenario->frame_count * (size_t)scenario->rects_per_frame;
        if (rect_count > SIZE_MAX / sizeof (workload_rect_t))
        {
            fprintf (stderr, "error: scenario %s overflows rect count\n", scenario->name);
            free_workload (workload);
            free (buffer);
            return 0;
        }

        scenario->rects = calloc (rect_count, sizeof (workload_rect_t));
        if (!scenario->rects)
        {
            fprintf (stderr, "error: failed to allocate rects for %s\n", scenario->name);
            free_workload (workload);
            free (buffer);
            return 0;
        }

        for (size_t rect_index = 0; rect_index < rect_count; ++rect_index)
        {
            uint32_t x_raw;
            uint32_t y_raw;

            if (!read_u32_le (buffer, size, &offset, &x_raw) ||
                !read_u32_le (buffer, size, &offset, &y_raw) ||
                !read_u32_le (buffer, size, &offset, &scenario->rects[rect_index].width) ||
                !read_u32_le (buffer, size, &offset, &scenario->rects[rect_index].height))
            {
                fprintf (stderr, "error: scenario %s rect data truncated\n", scenario->name);
                free_workload (workload);
                free (buffer);
                return 0;
            }

            scenario->rects[rect_index].x = (int32_t)x_raw;
            scenario->rects[rect_index].y = (int32_t)y_raw;
        }
    }

    if (offset != size)
    {
        fprintf (stderr, "error: workload has trailing bytes (%zu)\n", size - offset);
        free_workload (workload);
        free (buffer);
        return 0;
    }

    free (buffer);
    return 1;
}

static double
now_seconds (void)
{
    struct timespec ts;
    clock_gettime (CLOCK_MONOTONIC, &ts);
    return (double)ts.tv_sec + (double)ts.tv_nsec / 1000000000.0;
}

static void
run_pass (const workload_scenario_t *scenario,
          uint32_t                   frame_count,
          int                        collect_output,
          uint64_t *                 checksum)
{
    for (uint32_t frame_index = 0; frame_index < frame_count; ++frame_index)
    {
        const size_t frame_base = (size_t)frame_index * (size_t)scenario->rects_per_frame;

        pixman_region32_t region;
        pixman_region32_init (&region);

        for (uint32_t rect_offset = 0; rect_offset < scenario->rects_per_frame; ++rect_offset)
        {
            const workload_rect_t *rect = &scenario->rects[frame_base + rect_offset];
            pixman_region32_union_rect (&region,
                                        &region,
                                        rect->x,
                                        rect->y,
                                        rect->width,
                                        rect->height);
        }

        if (collect_output)
        {
            pixman_box32_t *extents = pixman_region32_extents (&region);
            int rect_count = pixman_region32_n_rects (&region);

            *checksum += (uint64_t)rect_count;
            if (extents)
            {
                *checksum += (uint64_t)(uint32_t)extents->x1;
                *checksum += (uint64_t)(uint32_t)extents->y1;
                *checksum += (uint64_t)(uint32_t)extents->x2;
                *checksum += (uint64_t)(uint32_t)extents->y2;
            }
        }

        pixman_region32_fini (&region);
    }
}

static double
measure_scenario (const workload_scenario_t *scenario,
                  int                        full_mode,
                  int                        collect_output,
                  uint64_t *                 out_checksum)
{
    const uint32_t frames_to_use = full_mode
        ? scenario->frame_count
        : (scenario->frame_count < 128 ? scenario->frame_count : 128);

    const double target_seconds = full_mode ? 1.20 : 0.30;

    uint64_t checksum = 0;
    run_pass (scenario, frames_to_use, collect_output, &checksum);

    int passes = 0;
    double elapsed = 0.0;
    const double start = now_seconds ();

    while (elapsed < target_seconds)
    {
        run_pass (scenario, frames_to_use, collect_output, &checksum);
        passes++;
        elapsed = now_seconds () - start;
    }

    const uint64_t processed_rects =
        (uint64_t)passes *
        (uint64_t)frames_to_use *
        (uint64_t)scenario->rects_per_frame;

    const double rects_per_sec =
        (processed_rects > 0 && elapsed > 0.0)
            ? ((double)processed_rects / elapsed)
            : 0.0;

    *out_checksum = checksum;
    return rects_per_sec;
}

static void
run_scenario (const workload_scenario_t *scenario,
              int                        full_mode,
              int                        diagnostic)
{
    uint64_t full_checksum = 0;
    const uint32_t frames_to_use = full_mode
        ? scenario->frame_count
        : (scenario->frame_count < 128 ? scenario->frame_count : 128);
    const double full_rects_per_sec = measure_scenario (scenario, full_mode, 1, &full_checksum);

    printf ("RESULT scenario=%s rects_per_sec=%.3f frames=%u rects_per_frame=%u checksum=%llu\n",
            scenario->name,
            full_rects_per_sec,
            frames_to_use,
            scenario->rects_per_frame,
            (unsigned long long)full_checksum);

    if (diagnostic)
    {
        uint64_t core_checksum = 0;
        const double core_rects_per_sec = measure_scenario (scenario, full_mode, 0, &core_checksum);
        const double output_overhead = core_rects_per_sec > 0.0
            ? (1.0 - (full_rects_per_sec / core_rects_per_sec))
            : 0.0;

        printf ("DIAG scenario=%s core_rects_per_sec=%.3f output_overhead_ratio=%.4f\n",
                scenario->name,
                core_rects_per_sec,
                output_overhead);
    }
}

int
main (int argc,
      char **argv)
{
    const char *workload_path = "Benchmarks/workloads/dirty_union_v1.bin";
    int full_mode = 0;
    int diagnostic = 0;

    for (int i = 1; i < argc; ++i)
    {
        if (strcmp (argv[i], "--workload") == 0)
        {
            if (++i >= argc)
            {
                fprintf (stderr, "error: missing value for --workload\n");
                return 1;
            }
            workload_path = argv[i];
        }
        else if (strcmp (argv[i], "--mode") == 0)
        {
            if (++i >= argc)
            {
                fprintf (stderr, "error: missing value for --mode\n");
                return 1;
            }

            if (strcmp (argv[i], "quick") == 0)
                full_mode = 0;
            else if (strcmp (argv[i], "full") == 0)
                full_mode = 1;
            else
            {
                fprintf (stderr, "error: invalid --mode value %s (quick|full)\n", argv[i]);
                return 1;
            }
        }
        else if (strcmp (argv[i], "--diagnostic") == 0)
        {
            diagnostic = 1;
        }
        else if (strcmp (argv[i], "--help") == 0 || strcmp (argv[i], "-h") == 0)
        {
            printf ("Usage: dirty_union_bench [--workload <path>] [--mode quick|full] [--diagnostic]\n");
            return 0;
        }
        else
        {
            fprintf (stderr, "error: unknown argument %s\n", argv[i]);
            return 1;
        }
    }

    workload_t workload;
    if (!parse_workload (workload_path, &workload))
        return 1;

    for (uint32_t scenario_index = 0; scenario_index < workload.scenario_count; ++scenario_index)
        run_scenario (&workload.scenarios[scenario_index], full_mode, diagnostic);

    free_workload (&workload);
    return 0;
}
