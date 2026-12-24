/* Native number formatting and process telemetry for OTLP/HTTP metrics. */
#include "ocg_runtime.h"

#include <inttypes.h>
#include <locale.h>

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#define PSAPI_VERSION 1
#include <windows.h>
#include <psapi.h>
#else
#include <sys/resource.h>
#include <unistd.h>
#ifdef __APPLE__
#include <mach/mach.h>
#endif
#endif

bool pocc_metrics_int(ocg_int value, uint8_t *text, ocg_int capacity)
{
    if (capacity < 1) return false;
    int length = snprintf((char *)text, (size_t)capacity, "%" PRIdMAX, (intmax_t)value);
    return length > 0 && length < capacity;
}

bool pocc_metrics_real(ocg_real_t value, uint8_t *text, ocg_int capacity)
{
    if (capacity < 1 || !isfinite(value)) return false;
    int digits = sizeof(ocg_real_t) == sizeof(float) ? 9 : 17;
    int length = snprintf((char *)text, (size_t)capacity, "%.*g", digits, (double)value);
    if (length < 1 || length >= capacity) return false;
    const char *separator = localeconv()->decimal_point;
    size_t size = strlen(separator);
    if (size && strcmp(separator, ".") != 0) {
        char *at = strstr((char *)text, separator);
        if (at) {
            memmove(at + 1, at + size, strlen(at + size) + 1);
            *at = '.';
        }
    }
    return true;
}

static void seconds(uint8_t *text, ocg_int capacity, uint64_t micros)
{
    if (capacity < 1) return;
    int length = snprintf((char *)text, (size_t)capacity, "%" PRIu64 ".%06" PRIu64,
                          micros / UINT64_C(1000000), micros % UINT64_C(1000000));
    if (length < 1 || length >= capacity) text[0] = 0;
}

static void bytes(uint8_t *text, ocg_int capacity, uint64_t value)
{
    if (capacity < 1 || value > INT64_MAX) return;
    int length = snprintf((char *)text, (size_t)capacity, "%" PRIu64, value);
    if (length < 1 || length >= capacity) text[0] = 0;
}

#ifdef _WIN32
static uint64_t filetime_ticks(FILETIME time)
{
    return ((uint64_t)time.dwHighDateTime << 32) | time.dwLowDateTime;
}
#endif

void pocc_metrics_process(uint8_t *cpu, ocg_int cpu_capacity, uint8_t *resident,
                          ocg_int resident_capacity, uint8_t *virtual_memory,
                          ocg_int virtual_capacity)
{
    if (cpu_capacity > 0) cpu[0] = 0;
    if (resident_capacity > 0) resident[0] = 0;
    if (virtual_capacity > 0) virtual_memory[0] = 0;
#ifdef _WIN32
    HANDLE process = GetCurrentProcess();
    FILETIME created, exited, kernel, user;
    if (GetProcessTimes(process, &created, &exited, &kernel, &user)) {
        uint64_t micros = filetime_ticks(kernel) / 10 + filetime_ticks(user) / 10;
        seconds(cpu, cpu_capacity, micros);
    }
    PROCESS_MEMORY_COUNTERS memory;
    if (GetProcessMemoryInfo(process, &memory, sizeof memory))
        bytes(resident, resident_capacity, (uint64_t)memory.WorkingSetSize);
#else
    struct rusage usage;
    if (getrusage(RUSAGE_SELF, &usage) == 0) {
        uint64_t micros = ((uint64_t)usage.ru_utime.tv_sec + (uint64_t)usage.ru_stime.tv_sec)
                         * UINT64_C(1000000) + usage.ru_utime.tv_usec + usage.ru_stime.tv_usec;
        seconds(cpu, cpu_capacity, micros);
    }
#if defined(__linux__)
    FILE *statm = fopen("/proc/self/statm", "r");
    if (statm) {
        uint64_t address_pages, resident_pages;
        long page = sysconf(_SC_PAGESIZE);
        int fields = fscanf(statm, "%" SCNu64 " %" SCNu64, &address_pages, &resident_pages);
        fclose(statm);
        if (fields == 2 && page > 0) {
            if (address_pages <= INT64_MAX / (uint64_t)page)
                bytes(virtual_memory, virtual_capacity, address_pages * (uint64_t)page);
            if (resident_pages <= INT64_MAX / (uint64_t)page)
                bytes(resident, resident_capacity, resident_pages * (uint64_t)page);
        }
    }
#elif defined(__APPLE__)
    mach_task_basic_info_data_t memory;
    mach_msg_type_number_t size = MACH_TASK_BASIC_INFO_COUNT;
    if (task_info(mach_task_self(), MACH_TASK_BASIC_INFO, (task_info_t)&memory, &size) == KERN_SUCCESS) {
        bytes(virtual_memory, virtual_capacity, memory.virtual_size);
        bytes(resident, resident_capacity, memory.resident_size);
    }
#endif
#endif
}
