/* Native runtime adapters for the ORPC host ABI. Coroutine entry and
   transfer follow Oberon07-tools/ORPC/host/host.c. */
#include "ocg_runtime.h"

#include <errno.h>
#include <inttypes.h>
#include <time.h>

#ifdef _WIN32
#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0600
#endif
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <conio.h>
#include <io.h>
#include <fcntl.h>
#else
#include <poll.h>
#include <signal.h>
#include <stddef.h>
#include <termios.h>
#include <ucontext.h>
#include <unistd.h>
#endif

static uint64_t micros(void)
{
#ifdef _WIN32
    LARGE_INTEGER now, frequency;
    QueryPerformanceCounter(&now);
    QueryPerformanceFrequency(&frequency);
    return now.QuadPart / frequency.QuadPart * UINT64_C(1000000) +
           now.QuadPart % frequency.QuadPart * UINT64_C(1000000) / frequency.QuadPart;
#else
    struct timespec now;
    if (clock_gettime(CLOCK_MONOTONIC, &now) != 0) abort();
    return (uint64_t)now.tv_sec * UINT64_C(1000000) + now.tv_nsec / 1000;
#endif
}

static uint64_t elapsed_micros(void)
{
    static uint64_t start;
    static bool started;
    uint64_t now = micros();
    if (!started) { start = now; started = true; }
    return now - start;
}

ocg_int host_time(void) { return (ocg_int)(elapsed_micros() / 1000); }
ocg_int host_utime(void) { return (ocg_int)elapsed_micros(); }
ocg_int pocc_host_unix_time(void) { return (ocg_int)time(NULL); }
void pocc_host_unix_nanos(uint8_t *text, ocg_int capacity)
{
    if (capacity < 1) return;
    text[0] = 0;
#ifdef _WIN32
    FILETIME now;
    GetSystemTimeAsFileTime(&now);
    uint64_t ticks = ((uint64_t)now.dwHighDateTime << 32) | now.dwLowDateTime;
    const uint64_t epoch = UINT64_C(116444736000000000);
    if (ticks < epoch) return;
    ticks -= epoch;
    uint64_t seconds = ticks / UINT64_C(10000000);
    unsigned long nanos = (unsigned long)(ticks % UINT64_C(10000000)) * 100;
#else
    struct timespec now;
    if (timespec_get(&now, TIME_UTC) != TIME_UTC || now.tv_sec < 0) return;
    uint64_t seconds = (uint64_t)now.tv_sec;
    unsigned long nanos = (unsigned long)now.tv_nsec;
#endif
    int length = snprintf((char *)text, (size_t)capacity, "%" PRIu64 "%09lu", seconds, nanos);
    if (length < 0 || length >= capacity) text[0] = 0;
}

void pocc_host_exit(ocg_int status) { exit((int)status); }

ocg_int pocc_host_getenv(const uint8_t *name, ocg_int name_length, uint8_t *dest, ocg_int capacity)
{
    if (name_length <= 0 || capacity <= 0 || !memchr(name, 0, (size_t)name_length)) return -1;
    const char *value = getenv((const char *)name);
    if (!value) return 0;
    size_t length = strlen(value);
    if (length == 0 || length >= (size_t)capacity) return -1;
    memcpy(dest, value, length + 1);
    return (ocg_int)length;
}

void pocc_host_sleep(ocg_int milliseconds)
{
#ifdef _WIN32
    while (milliseconds > 0) {
        DWORD step = milliseconds > 86400000 ? 86400000 : (DWORD)milliseconds;
        Sleep(step);
        milliseconds -= step;
    }
#else
    struct timespec duration = {milliseconds / 1000, milliseconds % 1000 * 1000000};
    while (nanosleep(&duration, &duration) < 0 && errno == EINTR) {}
#endif
}

#ifdef _WIN32
typedef struct { void *fiber; void (*entry)(void); } HostCoro;

static VOID WINAPI coroutine_entry(LPVOID arg)
{
    HostCoro *self = arg;
    self->entry();
    abort(); /* The scheduler's tasks never return. */
}

ocg_int host_coro_current_value(void)
{
    static HostCoro main;
    if (!main.fiber) {
        main.fiber = IsThreadAFiber() ? GetCurrentFiber() :
                     ConvertThreadToFiberEx(NULL, FIBER_FLAG_FLOAT_SWITCH);
        if (!main.fiber) ocg_fail("ConvertThreadToFiberEx failed", "Coroutines", 0);
    }
    return (ocg_int)(uintptr_t)&main;
}

void host_coro_make(void (*entry)(void), uint8_t *stack, ocg_int length, ocg_int *coro)
{
    uintptr_t alignment = _Alignof(HostCoro);
    uintptr_t address = ((uintptr_t)stack + alignment - 1) & ~(alignment - 1);
    HostCoro *self = (HostCoro *)address;
    self->entry = entry;
    self->fiber = CreateFiberEx(0, (SIZE_T)length, FIBER_FLAG_FLOAT_SWITCH, coroutine_entry, self);
    if (!self->fiber) ocg_fail("CreateFiberEx failed", "Coroutines", 0);
    *coro = (ocg_int)address;
}

void host_coro_transfer(ocg_int *from, ocg_int to)
{
    if (*from != to) SwitchToFiber(((HostCoro *)(uintptr_t)to)->fiber);
}
#else
#ifdef OCG_HAS_STACK_CHECK
static _Thread_local const ucontext_t *active_context;

bool ocg_host_coro_bounds(ocg_stack_range *range)
{
    if (!active_context || !active_context->uc_stack.ss_sp)
        return false;
    range->low = (uintptr_t)active_context->uc_stack.ss_sp;
    range->high = range->low + active_context->uc_stack.ss_size;
    return true;
}
#endif

ocg_int host_coro_current_value(void)
{
    static ucontext_t main;
    return (ocg_int)(uintptr_t)&main;
}

void host_coro_make(void (*entry)(void), uint8_t *stack, ocg_int length, ocg_int *coro)
{
    uintptr_t align = _Alignof(ucontext_t);
    uintptr_t addr = ((uintptr_t)stack + align - 1) & ~(align - 1);
    ucontext_t *ctx = (ucontext_t *)addr;
    uintptr_t bottom = (addr + sizeof *ctx + 15) & ~(uintptr_t)15;
    uintptr_t end = ((uintptr_t)stack + (uintptr_t)length) & ~(uintptr_t)15;
    if (length <= 0 || bottom >= end || end - bottom < 16384)
        ocg_fail("Stack too small", "Coroutines", 0);
    if (getcontext(ctx) < 0) ocg_fail("getcontext failed", "Coroutines", 0);
    ctx->uc_link = NULL;
    ctx->uc_stack.ss_sp = (void *)bottom;
    ctx->uc_stack.ss_size = end - bottom;
    ctx->uc_stack.ss_flags = 0;
    makecontext(ctx, entry, 0);
    *coro = (ocg_int)addr;
}

void host_coro_transfer(ocg_int *from, ocg_int to)
{
    if (*from == to) return;
    const ucontext_t *destination = (const ucontext_t *)(uintptr_t)to;
#ifdef OCG_HAS_STACK_CHECK
    const ucontext_t *previous = active_context;
    active_context = destination;
#endif
    int status = swapcontext((ucontext_t *)(uintptr_t)*from, destination);
#ifdef OCG_HAS_STACK_CHECK
    active_context = previous;
#endif
    if (status < 0) ocg_fail("swapcontext failed", "Coroutines", 0);
}
#endif

static int input_byte = -1;
static bool input_eof;
#ifdef _WIN32
static bool input_is_console(void) { return _isatty(_fileno(stdin)) != 0; }
#else
static struct termios original;
static bool tty_changed;

static void restore_terminal(void)
{
    if (tty_changed) tcsetattr(STDIN_FILENO, TCSANOW, &original);
}

static void signal_exit(int number)
{
    restore_terminal();
    _exit(128 + number);
}

static void setup_terminal(void)
{
    static bool initialized;
    if (initialized) return;
    initialized = true;
    if (tcgetattr(STDIN_FILENO, &original) == 0) {
        struct termios mode = original;
        mode.c_lflag &= (tcflag_t)~(ICANON | ECHO);
        mode.c_iflag &= (tcflag_t)~(ICRNL | INLCR | IGNCR);
        mode.c_cc[VMIN] = 1;
        mode.c_cc[VTIME] = 0;
        if (tcsetattr(STDIN_FILENO, TCSANOW, &mode) == 0) {
            tty_changed = true;
            atexit(restore_terminal);
            struct sigaction handler = {.sa_handler = signal_exit};
            sigemptyset(&handler.sa_mask);
            sigaction(SIGINT, &handler, NULL);
            sigaction(SIGTERM, &handler, NULL);
        }
    }
}
#endif

bool pocc_host_input_ready(void)
{
    if (input_byte >= 0) return true;
    if (input_eof) return false;
#ifdef _WIN32
    if (input_is_console()) {
        if (!_kbhit()) return false;
        input_byte = _getch();
        return true;
    }
    HANDLE input = (HANDLE)_get_osfhandle(_fileno(stdin));
    if (GetFileType(input) == FILE_TYPE_PIPE) {
        DWORD available;
        if (!PeekNamedPipe(input, NULL, 0, NULL, &available, NULL) || !available) return false;
    }
    unsigned char value;
    int count = _read(_fileno(stdin), &value, 1);
#else
    setup_terminal();
    struct pollfd poll_input = {STDIN_FILENO, POLLIN, 0};
    if (poll(&poll_input, 1, 0) <= 0) return false;
    unsigned char value;
    ssize_t count = read(STDIN_FILENO, &value, 1);
#endif
    if (count == 1) input_byte = value;
    else if (count == 0) input_eof = true;
    return input_byte >= 0;
}

uint8_t pocc_host_getchar(void)
{
    while (!pocc_host_input_ready()) {
        if (input_eof) return 0;
        pocc_host_sleep(1);
    }
    uint8_t byte = (uint8_t)input_byte;
    input_byte = -1;
    return byte;
}

void pocc_host_putchar(uint8_t byte)
{
#ifdef _WIN32
    static bool initialized;
    if (!initialized) {
        _setmode(_fileno(stdin), _O_BINARY);
        _setmode(_fileno(stdout), _O_BINARY);
        initialized = true;
    }
#endif
    putchar(byte);
    fflush(stdout);
}

ocg_real_t pocc_float32_from_bits(ocg_int word)
{
    uint32_t bits = (uint32_t)word;
    float value;
    memcpy(&value, &bits, sizeof value);
    return (ocg_real_t)value;
}

ocg_int pocc_float32_bits(ocg_real_t value)
{
    float single = (float)value;
    int32_t bits;
    memcpy(&bits, &single, sizeof bits);
    return bits;
}

ocg_int pocc_host_ror32(ocg_int value, ocg_int bits)
{
    uint32_t word = (uint32_t)value;
    unsigned shift = (unsigned)bits & 31;
    return (int32_t)((word >> shift) | (word << ((32 - shift) & 31)));
}

ocg_int pocc_host_load32le(ocg_int address)
{
    const uint8_t *p = (const uint8_t *)(uintptr_t)(ocg_uint)address;
    uint32_t word = (uint32_t)p[0] | (uint32_t)p[1] << 8 |
                    (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24;
    return (int32_t)word;
}

ocg_real_t pocc_host_sqrt(ocg_real_t x) { return sqrt(x); }
ocg_real_t pocc_host_log(ocg_real_t x) { return log(x); }
ocg_real_t pocc_host_exp(ocg_real_t x) { return exp(x); }
ocg_real_t pocc_host_sin(ocg_real_t x) { return sin(x); }
ocg_real_t pocc_host_cos(ocg_real_t x) { return cos(x); }
ocg_real_t pocc_host_atan(ocg_real_t x) { return atan(x); }

/* ORPC's REAL ABI follows pointer width. Convert at the float libm call. */
ocg_real_t pocc_host_sqrtf(ocg_real_t x) { return sqrtf((float)x); }
ocg_real_t pocc_host_logf(ocg_real_t x) { return logf((float)x); }
ocg_real_t pocc_host_expf(ocg_real_t x) { return expf((float)x); }
ocg_real_t pocc_host_sinf(ocg_real_t x) { return sinf((float)x); }
ocg_real_t pocc_host_cosf(ocg_real_t x) { return cosf((float)x); }
ocg_real_t pocc_host_atanf(ocg_real_t x) { return atanf((float)x); }
