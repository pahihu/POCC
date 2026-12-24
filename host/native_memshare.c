#include "ocg_runtime.h"

#include <errno.h>
#include <stdatomic.h>

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#else
#include <fcntl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>
#endif

enum {
    OK = 0, INVALID = 1, NOT_READY = 2, BUSY = 4,
    IO_ERROR = 6, PROTOCOL = 9, DISCONNECTED = 10, WOULD_BLOCK = 11
};
enum { NODE_COUNT = 32, CHANNEL_COUNT = 4, PAYLOAD = 256 };
enum { EMPTY, PENDING, READING, DONE };
enum { FILE_LOCK = 0, OWNER_LOCK = 1, DATA_LOCK = 1 + NODE_COUNT };

typedef struct {
    uint32_t state, source, generation, kind, length, result;
    uint8_t data[PAYLOAD];
} Slot;

typedef struct {
    uint32_t generation, registered;
    Slot slots[CHANNEL_COUNT];
} Node;

_Static_assert(sizeof(Node) == 1128, "MemShareChannel disk mapping layout");

static Node *nodes;
static int node_id = -1;
static uint32_t generation;
#ifdef _WIN32
static HANDLE file = INVALID_HANDLE_VALUE;

static int lock_byte(int offset)
{
    OVERLAPPED range = {0};
    range.Offset = (DWORD)offset;
    if (LockFileEx(file, LOCKFILE_EXCLUSIVE_LOCK | LOCKFILE_FAIL_IMMEDIATELY, 0, 1, 0, &range)) {
        atomic_thread_fence(memory_order_acquire);
        return OK;
    }
    return GetLastError() == ERROR_LOCK_VIOLATION ? BUSY : IO_ERROR;
}

static void unlock_byte(int offset)
{
    OVERLAPPED range = {0};
    range.Offset = (DWORD)offset;
    atomic_thread_fence(memory_order_release);
    if (!UnlockFileEx(file, 0, 1, 0, &range)) abort();
}

static bool open_file(const char *path)
{
    file = CreateFileA(path, GENERIC_READ | GENERIC_WRITE,
                       FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_ALWAYS,
                       FILE_ATTRIBUTE_NORMAL | FILE_FLAG_OPEN_REPARSE_POINT, NULL);
    if (file == INVALID_HANDLE_VALUE) return false;
    BY_HANDLE_FILE_INFORMATION info;
    if (!GetFileInformationByHandle(file, &info) ||
        (info.dwFileAttributes & (FILE_ATTRIBUTE_REPARSE_POINT | FILE_ATTRIBUTE_DIRECTORY))) {
        CloseHandle(file);
        file = INVALID_HANDLE_VALUE;
        return false;
    }
    return true;
}

static Node *map_file(size_t bytes)
{
    LARGE_INTEGER size;
    if (!GetFileSizeEx(file, &size) || (size.QuadPart != 0 && size.QuadPart != (LONGLONG)bytes))
        return NULL;
    HANDLE mapping = CreateFileMappingA(file, NULL, PAGE_READWRITE, 0, (DWORD)bytes, NULL);
    if (!mapping) return NULL;
    void *data = MapViewOfFile(mapping, FILE_MAP_WRITE, 0, 0, bytes);
    CloseHandle(mapping);
    return data;
}

static void close_file(void)
{
    CloseHandle(file);
    file = INVALID_HANDLE_VALUE;
}
#else
static int file = -1;

static int set_lock(int offset, short type)
{
    struct flock lock = { .l_type = type, .l_whence = SEEK_SET, .l_start = offset, .l_len = 1 };
    int result;
    do { result = fcntl(file, F_SETLK, &lock); } while (result < 0 && errno == EINTR);
    if (result == 0) return OK;
    return errno == EACCES || errno == EAGAIN ? BUSY : IO_ERROR;
}

static int lock_byte(int offset)
{
    int status = set_lock(offset, F_WRLCK);
    if (status == OK) atomic_thread_fence(memory_order_acquire);
    return status;
}

static void unlock_byte(int offset)
{
    atomic_thread_fence(memory_order_release);
    if (set_lock(offset, F_UNLCK) != OK) abort();
}

static bool open_file(const char *path)
{
    file = open(path, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0600);
    if (file < 0) return false;
    struct stat info;
    if (fstat(file, &info) < 0 || !S_ISREG(info.st_mode) || info.st_uid != geteuid() ||
        (info.st_mode & (S_IRWXG | S_IRWXO))) {
        close(file);
        file = -1;
        return false;
    }
    return true;
}

static Node *map_file(size_t bytes)
{
    struct stat info;
    if (fstat(file, &info) < 0) return NULL;
    if (info.st_size == 0 && ftruncate(file, (off_t)bytes) < 0) return NULL;
    if (info.st_size != 0 && info.st_size != (off_t)bytes) return NULL;
    void *data = mmap(NULL, bytes, PROT_READ | PROT_WRITE, MAP_SHARED, file, 0);
    return data == MAP_FAILED ? NULL : data;
}

static void close_file(void)
{
    close(file);
    file = -1;
}
#endif

static int open_mapping(void)
{
    const char *dir = getenv("POCC_MEMSHARE_DIR");
    if (!dir || !*dir) {
#ifdef _WIN32
        dir = getenv("LOCALAPPDATA");
        if (!dir || !*dir) dir = getenv("USERPROFILE");
#else
        dir = getenv("HOME");
#endif
    }
    if (!dir || !*dir) return IO_ERROR;
    const char suffix[] = "/.pocc-memshare-v1";
    char *path = malloc(strlen(dir) + sizeof suffix);
    if (!path) return IO_ERROR;
    strcpy(path, dir);
    strcat(path, suffix);
    bool opened = open_file(path);
    free(path);
    if (!opened) return IO_ERROR;
    int status = lock_byte(FILE_LOCK);
    if (status == OK) {
        nodes = map_file(NODE_COUNT * sizeof *nodes);
        unlock_byte(FILE_LOCK);
        if (!nodes) status = IO_ERROR;
    } else if (status == BUSY) {
        status = WOULD_BLOCK;
    }
    if (status != OK) close_file();
    return status;
}

/* The caller holds the node's data lock. A dead process releases its owner byte. */
static int owner_status(int id)
{
    if (id == node_id) return OK;
    int status = lock_byte(OWNER_LOCK + id);
    if (status == BUSY) return OK;
    if (status != OK) return status;
    unlock_byte(OWNER_LOCK + id);
    return DISCONNECTED;
}

static int sender_status(const Slot *slot)
{
    int source = (int)slot->source;
    if (source < 0 || source >= NODE_COUNT) return IO_ERROR;
    if (source == node_id) return slot->generation == generation ? OK : DISCONNECTED;
    int status = lock_byte(DATA_LOCK + source);
    if (status != OK) return status;
    status = owner_status(source);
    if (status == OK && nodes[source].generation != slot->generation) status = DISCONNECTED;
    unlock_byte(DATA_LOCK + source);
    return status;
}

ocg_int pocc_memshare_start(ocg_int id)
{
    if (id < 0 || id >= NODE_COUNT) return INVALID;
    if (node_id >= 0) return node_id == id ? OK : BUSY;
    int status = nodes ? OK : open_mapping();
    if (status != OK) return status;
    int offset = DATA_LOCK + (int)id;
    status = lock_byte(offset);
    if (status != OK) return status == BUSY ? WOULD_BLOCK : status;
    status = lock_byte(OWNER_LOCK + (int)id);
    if (status == OK) {
        Node *node = &nodes[id];
        uint32_t next = node->generation + 1;
        if (next == 0 || next > INT32_MAX) next = 1;
        node->generation = next;
        node->registered = 0;
        memset(node->slots, 0, sizeof node->slots);
        generation = next;
        node_id = (int)id;
    }
    unlock_byte(offset);
    return status;
}

ocg_int pocc_memshare_register(ocg_int channel)
{
    if (node_id < 0) return NOT_READY;
    if (channel < 0 || channel >= CHANNEL_COUNT) return INVALID;
    int status = lock_byte(DATA_LOCK + node_id);
    if (status != OK) return status == BUSY ? WOULD_BLOCK : status;
    nodes[node_id].registered |= UINT32_C(1) << channel;
    unlock_byte(DATA_LOCK + node_id);
    return OK;
}

ocg_int pocc_memshare_submit(ocg_int dest, ocg_int channel, ocg_int kind,
                            const uint8_t *data, ocg_int capacity, ocg_int length, ocg_int *ticket)
{
    if (node_id < 0) return NOT_READY;
    if (dest < 0 || dest >= NODE_COUNT || dest == node_id || channel < 0 ||
        channel >= CHANNEL_COUNT || length < 0 || length > capacity || length > PAYLOAD)
        return INVALID;
    int offset = DATA_LOCK + (int)dest;
    int status = lock_byte(offset);
    if (status != OK) return status == BUSY ? WOULD_BLOCK : status;
    Node *node = &nodes[dest];
    Slot *slot = &node->slots[channel];
    status = owner_status((int)dest);
    if (status == OK && !(node->registered & (UINT32_C(1) << channel))) status = INVALID;
    if (status == OK && slot->state != EMPTY) {
        if (slot->state == READING ||
            (slot->source == (uint32_t)node_id && slot->generation == generation)) {
            status = WOULD_BLOCK;
        } else {
            status = sender_status(slot);
            if (status == DISCONNECTED) status = OK;
            else if (status == OK || status == BUSY) status = WOULD_BLOCK;
        }
    }
    if (status == OK) {
        slot->state = EMPTY;
        slot->source = (uint32_t)node_id;
        slot->generation = generation;
        slot->kind = (uint32_t)kind;
        slot->length = (uint32_t)length;
        memcpy(slot->data, data, (size_t)length);
        atomic_thread_fence(memory_order_release);
        slot->state = PENDING;
        *ticket = node->generation;
    }
    unlock_byte(offset);
    return status;
}

ocg_int pocc_memshare_result(ocg_int dest, ocg_int channel, ocg_int ticket)
{
    if (node_id < 0) return NOT_READY;
    if (dest < 0 || dest >= NODE_COUNT || dest == node_id || channel < 0 || channel >= CHANNEL_COUNT)
        return INVALID;
    int offset = DATA_LOCK + (int)dest;
    int status = lock_byte(offset);
    if (status != OK) return status == BUSY ? WOULD_BLOCK : status;
    Node *node = &nodes[dest];
    Slot *slot = &node->slots[channel];
    if (node->generation != (uint32_t)ticket || slot->state == EMPTY ||
        slot->source != (uint32_t)node_id || slot->generation != generation) {
        status = DISCONNECTED;
    } else if (slot->state == DONE) {
        status = (int)slot->result;
        slot->state = EMPTY;
    } else {
        status = owner_status((int)dest);
        if (status == OK) status = WOULD_BLOCK;
    }
    unlock_byte(offset);
    return status;
}

/* A null buffer probes readiness. Fetch reserves the slot until Finish. */
static int inspect(ocg_int channel, uint8_t *data, ocg_int capacity, ocg_int *kind, ocg_int *length)
{
    if (node_id < 0) return NOT_READY;
    if (channel < 0 || channel >= CHANNEL_COUNT) return INVALID;
    int offset = DATA_LOCK + node_id;
    int status = lock_byte(offset);
    if (status != OK) return status == BUSY ? WOULD_BLOCK : status;
    Slot *slot = &nodes[node_id].slots[channel];
    status = WOULD_BLOCK;
    if (!(nodes[node_id].registered & (UINT32_C(1) << channel))) {
        status = INVALID;
    } else if (slot->state == PENDING) {
        status = sender_status(slot);
        if (status == DISCONNECTED) {
            slot->state = EMPTY;
            status = WOULD_BLOCK;
        } else if (status == BUSY) {
            status = WOULD_BLOCK;
        } else if (status == OK && data) {
            if (capacity < 0 || slot->length > PAYLOAD || slot->length > (uint32_t)capacity) {
                slot->result = PROTOCOL;
                atomic_thread_fence(memory_order_release);
                slot->state = DONE;
                status = PROTOCOL;
            } else {
                memcpy(data, slot->data, slot->length);
                *length = slot->length;
                *kind = slot->kind;
                slot->state = READING;
            }
        }
    }
    unlock_byte(offset);
    return status;
}

ocg_int pocc_memshare_peek(ocg_int channel)
{
    return inspect(channel, NULL, 0, NULL, NULL);
}

ocg_int pocc_memshare_fetch(ocg_int channel, uint8_t *data, ocg_int capacity,
                            ocg_int *kind, ocg_int *length)
{
    return inspect(channel, data, capacity, kind, length);
}

ocg_int pocc_memshare_finish(ocg_int channel, ocg_int result)
{
    if (node_id < 0) return NOT_READY;
    if (channel < 0 || channel >= CHANNEL_COUNT) return INVALID;
    int offset = DATA_LOCK + node_id;
    int status = lock_byte(offset);
    if (status != OK) return status == BUSY ? WOULD_BLOCK : status;
    Slot *slot = &nodes[node_id].slots[channel];
    if (slot->state == READING) {
        slot->result = (uint32_t)result;
        atomic_thread_fence(memory_order_release);
        slot->state = DONE;
    } else status = IO_ERROR;
    unlock_byte(offset);
    return status;
}
