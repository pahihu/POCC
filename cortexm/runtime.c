#include <errno.h>
#include <stddef.h>
#include <stdint.h>
#include "cortexm/coro.h"

extern char end;

int32_t comstime_heap_start(void)
{
    return (int32_t)(uintptr_t)&end;
}

/* The startup vector sets MSP to 0x40080000. Keep the last 64 KiB for MSP. */
void *_sbrk(ptrdiff_t increment)
{
    static char *next = &end;
    const uintptr_t limit = 0x40070000u;
    uintptr_t current = (uintptr_t)next;

    if ((increment >= 0 && (current > limit || (uintptr_t)increment > limit-current)) ||
        (increment < 0 && (uintptr_t)0 - (uintptr_t)increment > current-(uintptr_t)&end)) {
        errno = ENOMEM;
        return (void *)-1;
    }
    next += increment;
    return (void *)current;
}

int32_t comstime_coro_current(int32_t *context)
{
    coroutine_t *descriptor;
    int result = coro_current(&descriptor);
    if (!result) *context = (int32_t)(uintptr_t)descriptor;
    return result;
}

int32_t comstime_coro_new(void (*proc)(void), uint8_t *stack, int32_t bytes, int32_t *context)
{
    coroutine_t *descriptor;
    int result = coro_new(proc, stack, bytes, &descriptor);
    if (!result) *context = (int32_t)(uintptr_t)descriptor;
    return result;
}

void comstime_coro_transfer(int32_t from, int32_t to)
{
    coro_transfer((coroutine_t *)(uintptr_t)from, (coroutine_t *)(uintptr_t)to);
}
