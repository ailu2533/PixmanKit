#include <stdio.h>
#include <pixman.h>

void
_pixman_log_error (const char *function,
                   const char *message)
{
    (void)function;
    (void)message;
}

void
_pixman_log_warning (const char *function,
                     const char *message)
{
    (void)function;
    (void)message;
}

uint32_t *
pixman_image_get_data (pixman_image_t *image)
{
    (void)image;
    return NULL;
}

int
pixman_image_get_width (pixman_image_t *image)
{
    (void)image;
    return 0;
}

int
pixman_image_get_height (pixman_image_t *image)
{
    (void)image;
    return 0;
}

int
pixman_image_get_stride (pixman_image_t *image)
{
    (void)image;
    return 0;
}
