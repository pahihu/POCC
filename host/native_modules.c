#include "ocg_runtime.h"
#include "ocg_shared.h"

#if defined(POCC_SHARED_HOST)
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <wchar.h>
#else
#include <dlfcn.h>
#include <errno.h>
#include <limits.h>
#include <unistd.h>
#ifdef __APPLE__
#include <mach-o/dyld.h>
#endif
#endif
#endif

enum {
    module_ok = 0, module_bad_name = 1, module_no_file = 2,
    module_bad_version = 4, module_bad_object = 5, module_disabled = 9
};

#if defined(POCC_SHARED_HOST)
#ifdef _WIN32
typedef HMODULE module_handle;
static module_handle open_library(const char *name, ocg_int *status)
{
    const DWORD capacity = 32768;
    wchar_t *path = calloc(capacity, sizeof(*path));
    if (!path) return NULL;
    DWORD length = GetModuleFileNameW(NULL, path, capacity);
    wchar_t *slash = length && length < capacity ? wcsrchr(path, L'\\') : NULL;
    if (!slash && length && length < capacity) slash = wcsrchr(path, L'/');
    module_handle handle = NULL;
    if (slash && (size_t)(path + capacity - (slash + 1)) >= strlen(name) + sizeof("lib.dll")) {
        wchar_t *dest = slash + 1;
        memcpy(dest, L"lib", 3 * sizeof(*dest));
        dest += 3;
        while (*name) *dest++ = (unsigned char)*name++;
        memcpy(dest, L".dll", sizeof(L".dll"));
        if (GetFileAttributesW(path) == INVALID_FILE_ATTRIBUTES) {
            DWORD error = GetLastError();
            if (error == ERROR_FILE_NOT_FOUND || error == ERROR_PATH_NOT_FOUND)
                *status = module_no_file;
        } else {
            handle = LoadLibraryExW(path, NULL,
                LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32);
        }
    }
    free(path);
    return handle;
}

static ocg_shared_entry find_entry(module_handle handle, const char *symbol)
{
    return (ocg_shared_entry)GetProcAddress(handle, symbol);
}

static void close_library(module_handle handle) { FreeLibrary(handle); }
#else
typedef void *module_handle;
static module_handle open_library(const char *name, ocg_int *status)
{
    char *path = malloc(PATH_MAX);
    if (!path) return NULL;
#ifdef __APPLE__
    uint32_t capacity = PATH_MAX;
    const char *extension = ".dylib";
    bool found = _NSGetExecutablePath(path, &capacity) == 0;
    char *resolved = found ? realpath(path, NULL) : NULL;
    found = resolved && strlen(resolved) < PATH_MAX;
    if (found) strcpy(path, resolved);
    free(resolved);
#else
    const char *extension = ".so";
    ssize_t length = readlink("/proc/self/exe", path, PATH_MAX);
    bool found = length > 0 && length < PATH_MAX;
    if (found) path[length] = '\0';
#endif
    char *slash = found ? strrchr(path, '/') : NULL;
    module_handle handle = NULL;
    if (slash) {
        size_t remaining = (size_t)(path + PATH_MAX - (slash + 1));
        int length = snprintf(slash + 1, remaining, "lib%s%s", name, extension);
        if (length >= 0 && (size_t)length < remaining) {
            if (access(path, F_OK) == 0) handle = dlopen(path, RTLD_NOW | RTLD_LOCAL);
            else if (errno == ENOENT || errno == ENOTDIR) *status = module_no_file;
        }
    }
    free(path);
    return handle;
}

static ocg_shared_entry find_entry(module_handle handle, const char *symbol)
{
    return (ocg_shared_entry)dlsym(handle, symbol);
}

static void close_library(module_handle handle) { dlclose(handle); }
#endif

static bool valid_name(const uint8_t *name, ocg_int capacity)
{
    for (ocg_int i = 0; i < capacity && i < 32; ++i) {
        unsigned c = name[i];
        if (!c) return i != 0;
        if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
              (i && ((c >= '0' && c <= '9') || c == '_'))))
            return false;
    }
    return false;
}
#endif

ocg_int pocc_host_module_open(const uint8_t *name, ocg_int capacity,
    ocg_int *context, ocg_int *count)
{
#if defined(POCC_SHARED_HOST)
    if (!valid_name(name, capacity)) return module_bad_name;
    ocg_int status = module_bad_object;
    module_handle handle = open_library((const char *)name, &status);
    if (!handle) return status;

    char symbol[sizeof("ocg_module_") + 31];
    snprintf(symbol, sizeof(symbol), "ocg_module_%s", (const char *)name);
    ocg_shared_entry entry = find_entry(handle, symbol);
    const ocg_shared_module *module = entry ? entry() : NULL;
    if (module && module->abi != OCG_SHARED_ABI) status = module_bad_version;
    else if (module && module->name && strcmp(module->name, (const char *)name) == 0 &&
             module->init && module->command_count <= OCG_INT_MAX &&
             (!module->command_count || module->commands)) {
        /* Oberon can retain commands and record tags for the process lifetime. */
        *context = (ocg_int)(uintptr_t)module;
        *count = (ocg_int)module->command_count;
        return module_ok;
    }
    close_library(handle);
    return status;
#else
    (void)name;
    (void)capacity;
    (void)context;
    (void)count;
    return module_disabled;
#endif
}

void pocc_host_module_init(ocg_int context)
{
    const ocg_shared_module *module = (const ocg_shared_module *)(uintptr_t)(ocg_uint)context;
    module->init();
}

ocg_shared_proc pocc_host_module_command(ocg_int context, ocg_int number, uint8_t (*name)[32])
{
    const ocg_shared_module *module = (const ocg_shared_module *)(uintptr_t)(ocg_uint)context;
    const ocg_shared_command *command = &module->commands[number];
    size_t length = strlen(command->name) + 1;
    if (length > sizeof(*name)) return NULL;
    memcpy(*name, command->name, length);
    return command->run;
}
