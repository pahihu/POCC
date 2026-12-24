#include "ocg_runtime.h"

#include <errno.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <time.h>

#ifdef _WIN32
#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0600
#endif
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <io.h>
#include <process.h>
#define close _close
#define unlink _unlink
#define getpid _getpid
#else
#include <unistd.h>
#endif

enum {
    FLAT_OK = 0, FLAT_UNMOUNTED = 1, FLAT_MISSING = 2, FLAT_EXISTS = 3,
    FLAT_BAD_NAME = 4, FLAT_BUSY = 5, FLAT_NO_SPACE = 6,
    FLAT_BAD_ARGUMENT = 7, FLAT_IO = 9, FLAT_TOO_LARGE = 11
};

typedef struct File File;
struct File {
    File *next;
    int fd;
    bool staged, dirty;
    char path[];
};

static char *root;
static File *files;
static unsigned stage_sequence;
static const int64_t maximum_size = INT32_MAX;

static ocg_int flat_error(int code)
{
    switch (code) {
    case ENOENT: return FLAT_MISSING;
    case EEXIST: return FLAT_EXISTS;
    case ENOSPC: case ENOMEM: case EMFILE: return FLAT_NO_SPACE;
    case EBUSY: return FLAT_BUSY;
    case EINVAL: case ELOOP: return FLAT_BAD_NAME;
    case EFBIG: return FLAT_TOO_LARGE;
    default: return FLAT_IO;
    }
}

static File *file_at(ocg_int handle)
{
    return (File *)(uintptr_t)(ocg_uint)handle;
}

static bool valid_name(const uint8_t *name, ocg_int length)
{
    ocg_int n = 0;
    while (n < length && n < 20 && name[n]) {
        if (name[n] < 32 || strchr("/\\:*?\"<>|", name[n])) return false;
        ++n;
    }
    if (n == 0 || n == length || n >= 20 || name[n-1] == '.' || name[n-1] == ' ')
        return false;
#ifdef _WIN32
    /* Win32 interprets these as devices even with an extension. */
    char stem[20];
    size_t i = 0;
    while (i < (size_t)n && name[i] != '.') {
        unsigned char ch = name[i];
        stem[i++] = ch >= 'a' && ch <= 'z' ? (char)(ch - 'a' + 'A') : (char)ch;
    }
    while (i && stem[i-1] == ' ') --i;
    stem[i] = 0;
    if (!strcmp(stem, "CON") || !strcmp(stem, "PRN") || !strcmp(stem, "AUX") ||
        !strcmp(stem, "NUL") || !strcmp(stem, "CONIN$") || !strcmp(stem, "CONOUT$") ||
        (i == 4 && (!memcmp(stem, "COM", 3) || !memcmp(stem, "LPT", 3)) &&
         stem[3] >= '0' && stem[3] <= '9'))
        return false;
#endif
    return true;
}

bool flat_name_ok(const uint8_t *name, ocg_int length)
{
    return valid_name(name, length);
}

static char *join(const char *name)
{
    size_t n = strlen(root) + strlen(name) + 2;
    char *path = malloc(n);
    if (path) snprintf(path, n, "%s/%s", root, name);
    return path;
}

#ifdef _WIN32
static ocg_int regular_file(const char *path)
{
    DWORD attrs = GetFileAttributesA(path);
    if (attrs == INVALID_FILE_ATTRIBUTES) {
        DWORD err = GetLastError();
        return err == ERROR_FILE_NOT_FOUND || err == ERROR_PATH_NOT_FOUND ? FLAT_MISSING : FLAT_IO;
    }
    return attrs & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT) ? FLAT_BAD_NAME : FLAT_OK;
}

static int open_file(const char *path, bool create, bool writable)
{
    DWORD access = GENERIC_READ | (writable ? GENERIC_WRITE : 0);
    HANDLE h = CreateFileA(path, access,
                           FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                           NULL, create ? CREATE_NEW : OPEN_EXISTING,
                           FILE_ATTRIBUTE_NORMAL | FILE_FLAG_OPEN_REPARSE_POINT, NULL);
    if (h == INVALID_HANDLE_VALUE) {
        DWORD err = GetLastError();
        errno = err == ERROR_FILE_NOT_FOUND || err == ERROR_PATH_NOT_FOUND ? ENOENT :
                err == ERROR_FILE_EXISTS || err == ERROR_ALREADY_EXISTS ? EEXIST :
                err == ERROR_DISK_FULL ? ENOSPC : EACCES;
        return -1;
    }
    BY_HANDLE_FILE_INFORMATION info;
    if (!GetFileInformationByHandle(h, &info) ||
        (info.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT))) {
        CloseHandle(h);
        errno = EINVAL;
        return -1;
    }
    int fd = _open_osfhandle((intptr_t)h, _O_BINARY | _O_NOINHERIT | (writable ? _O_RDWR : _O_RDONLY));
    if (fd < 0) CloseHandle(h);
    return fd;
}
#else
static ocg_int regular_file(const char *path)
{
    struct stat info;
    if (lstat(path, &info) < 0) return flat_error(errno);
    return S_ISREG(info.st_mode) ? FLAT_OK : FLAT_BAD_NAME;
}

static int open_file(const char *path, bool create, bool writable)
{
    return open(path, (writable ? O_RDWR : O_RDONLY) | O_CLOEXEC | O_NOFOLLOW |
                O_NONBLOCK | (create ? O_CREAT | O_EXCL : 0), 0666);
}
#endif

ocg_int flat_mount(void)
{
    const char *directory = getenv("FLATDIR");
    if (!directory || !*directory) directory = ".";
#ifdef _WIN32
    char *path = _fullpath(NULL, directory, 0);
    struct _stat64 info;
    bool ok = path && _stat64(path, &info) == 0 && (info.st_mode & _S_IFMT) == _S_IFDIR;
#else
    char *path = realpath(directory, NULL);
    struct stat info;
    bool ok = path && stat(path, &info) == 0 && S_ISDIR(info.st_mode);
#endif
    if (!ok) { free(path); return FLAT_UNMOUNTED; }
    root = path;
    return FLAT_OK;
}

void flat_unmount(void)
{
    free(root);
    root = NULL;
}

ocg_int flat_sync(void)
{
    for (File *file = files; file; file = file->next) {
        if (!file->dirty) continue;
#ifdef _WIN32
        if (_commit(file->fd) < 0) return flat_error(errno);
#else
        if (fsync(file->fd) < 0) return flat_error(errno);
#endif
        file->dirty = false;
    }
    return FLAT_OK;
}

static ocg_int named_path(const uint8_t *name, ocg_int length, char **path)
{
    if (!root) return FLAT_UNMOUNTED;
    if (!valid_name(name, length)) return FLAT_BAD_NAME;
    *path = join((const char *)name);
    return *path ? FLAT_OK : FLAT_NO_SPACE;
}

ocg_int flat_probe(const uint8_t *name, ocg_int length)
{
    char *path = NULL;
    ocg_int status = named_path(name, length, &path);
    if (status == FLAT_OK) status = regular_file(path);
    free(path);
    return status;
}

ocg_int flat_open(const uint8_t *name, ocg_int length, ocg_int mode,
                 ocg_int *handle, ocg_int *size, ocg_int *modified)
{
    int fd = -1;
    char *path = NULL;
    ocg_int status = FLAT_OK;

    if (!root) return FLAT_UNMOUNTED;
    if (mode == 2) {
        for (int attempt = 0; attempt < 100; ++attempt) {
            char temporary[64];
            snprintf(temporary, sizeof temporary, ".comstime-%lu-%u.tmp",
                     (unsigned long)getpid(), ++stage_sequence);
            free(path);
            path = join(temporary);
            if (!path) return FLAT_NO_SPACE;
            fd = open_file(path, true, true);
            if (fd >= 0 || errno != EEXIST) break;
        }
    } else {
        status = named_path(name, length, &path);
        if (status != FLAT_OK) return status;
        if (mode == 0) status = regular_file(path);
        if (status == FLAT_OK) {
            fd = open_file(path, mode == 1, true);
            if (mode == 0 && fd < 0 && (errno == EACCES || errno == EROFS))
                fd = open_file(path, false, false);
        }
    }
    if (fd < 0) {
        if (status == FLAT_OK) status = flat_error(errno);
        free(path);
        return status;
    }

#ifdef _WIN32
    struct _stat64 info;
    bool ok = _fstat64(fd, &info) == 0 && (info.st_mode & _S_IFMT) == _S_IFREG;
#else
    struct stat info;
    bool ok = fstat(fd, &info) == 0 && S_ISREG(info.st_mode);
#endif
    if (!ok || info.st_size < 0 || info.st_size > maximum_size) {
        status = ok ? FLAT_TOO_LARGE : FLAT_IO;
    } else {
        File *file = malloc(sizeof *file + strlen(root) + 66);
        if (file) {
            *file = (File){files, fd, mode == 2, false};
            strcpy(file->path, path);
            files = file;
            *size = (ocg_int)info.st_size;
            *modified = (ocg_int)info.st_mtime;
            *handle = (ocg_int)(uintptr_t)file;
        } else {
            status = FLAT_NO_SPACE;
        }
    }
    if (status != FLAT_OK) {
        close(fd);
        if (mode != 0) unlink(path);
    }
    free(path);
    return status;
}

ocg_int flat_close(ocg_int handle)
{
    File *file = file_at(handle);
    File **link = &files;
    while (*link != file) link = &(*link)->next;
    *link = file->next;
    ocg_int status = close(file->fd) < 0 ? flat_error(errno) : FLAT_OK;
    if (file->staged && unlink(file->path) < 0 && status == FLAT_OK) status = flat_error(errno);
    free(file);
    return status;
}

ocg_int flat_read(ocg_int handle, ocg_int pos, uint8_t *data, ocg_int length, ocg_int count)
{
    int fd = file_at(handle)->fd;
    if (pos < 0 || count < 0 || count > length || count > maximum_size - pos) return -FLAT_BAD_ARGUMENT;
    ocg_int done = 0;
    while (done < count) {
#ifdef _WIN32
        if (_lseeki64(fd, pos + done, SEEK_SET) < 0) return -flat_error(errno);
        int n = _read(fd, data + done, (unsigned)(count - done));
#else
        ssize_t n = pread(fd, data + done, (size_t)(count - done), pos + done);
#endif
        if (n < 0 && errno == EINTR) continue;
        if (n < 0) return done ? done : -flat_error(errno);
        if (!n) break;
        done += n;
    }
    return done;
}

ocg_int flat_write(ocg_int handle, ocg_int pos, const uint8_t *data, ocg_int length, ocg_int count)
{
    File *file = file_at(handle);
    if (pos < 0 || count < 0 || count > length || count > maximum_size - pos) return -FLAT_BAD_ARGUMENT;
    ocg_int done = 0;
    while (done < count) {
#ifdef _WIN32
        if (_lseeki64(file->fd, pos + done, SEEK_SET) < 0) return -flat_error(errno);
        int n = _write(file->fd, data + done, (unsigned)(count - done));
#else
        ssize_t n = pwrite(file->fd, data + done, (size_t)(count - done), pos + done);
#endif
        if (n < 0 && errno == EINTR) continue;
        if (n < 0) return done ? done : -flat_error(errno);
        if (!n) break;
        done += n;
        file->dirty = true;
    }
    return done;
}

ocg_int flat_truncate(ocg_int handle)
{
    File *file = file_at(handle);
#ifdef _WIN32
    int error = _chsize_s(file->fd, 0);
    if (error) return flat_error(error);
#else
    if (ftruncate(file->fd, 0) < 0) return flat_error(errno);
#endif
    file->dirty = true;
    return FLAT_OK;
}

ocg_int flat_delete(const uint8_t *name, ocg_int length)
{
    char *path;
    ocg_int status = named_path(name, length, &path);
    if (status != FLAT_OK) return status;
    status = regular_file(path);
    if (status == FLAT_OK && unlink(path) < 0) status = flat_error(errno);
    free(path);
    return status;
}

bool flat_same(ocg_int a, ocg_int b)
{
    if (a == b) return true;
#ifdef _WIN32
    BY_HANDLE_FILE_INFORMATION first, second;
    return GetFileInformationByHandle((HANDLE)_get_osfhandle(file_at(a)->fd), &first) &&
           GetFileInformationByHandle((HANDLE)_get_osfhandle(file_at(b)->fd), &second) &&
           first.dwVolumeSerialNumber == second.dwVolumeSerialNumber &&
           first.nFileIndexHigh == second.nFileIndexHigh && first.nFileIndexLow == second.nFileIndexLow;
#else
    struct stat first, second;
    return fstat(file_at(a)->fd, &first) == 0 && fstat(file_at(b)->fd, &second) == 0 &&
           first.st_dev == second.st_dev && first.st_ino == second.st_ino;
#endif
}

ocg_int flat_publish(ocg_int handle, const uint8_t *name, ocg_int length)
{
    File *file = file_at(handle);
    char *path;
    ocg_int status = named_path(name, length, &path);
    if (status != FLAT_OK) return status;
    status = regular_file(path);
    if (status == FLAT_OK || status == FLAT_MISSING) {
#ifdef _WIN32
        status = MoveFileExA(file->path, path, MOVEFILE_REPLACE_EXISTING) ? FLAT_OK : FLAT_IO;
#else
        status = rename(file->path, path) == 0 ? FLAT_OK : flat_error(errno);
#endif
        if (status == FLAT_OK) {
            /* A native pathname is separate from the stable open descriptor. */
            strcpy(file->path, path);
            file->staged = false;
        }
    }
    free(path);
    return status;
}
