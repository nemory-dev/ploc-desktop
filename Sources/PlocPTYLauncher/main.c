#include "PlocProcessSupport.h"
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <poll.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

extern char **environ;

static long long milliseconds(void) {
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return now.tv_sec * 1000LL + now.tv_nsec / 1000000;
}

static long number(const char *text) {
    char *end;
    errno = 0;
    long value = strtol(text, &end, 10);
    return errno || !*text || *end ? -1 : value;
}

// G0 is intentionally synthetic-only, including when invoked without XCTest.
static int synthetic_allowed(int argc, char **argv) {
    const char *executable = argv[5], *directory = argv[4];
    const char *mode = getenv("PLOC_TEST_MODE");
    const char *root = getenv("PLOC_TEST_ROOT");
    const char *allowed = getenv("PLOC_TEST_EXECUTABLE");
    char resolved[PATH_MAX], resolved_root[PATH_MAX];
    struct stat info;
    if (!mode || strcmp(mode, "1") || !root || !allowed ||
        !realpath(executable, resolved) || !realpath(root, resolved_root) ||
        strcmp(allowed, resolved) || strcmp(directory, resolved_root) ||
        stat(resolved_root, &info) || !S_ISDIR(info.st_mode) || info.st_uid != getuid()) return 0;
    if (!strcmp(resolved, "/usr/bin/sandbox-exec")) {
        const char *wrapped = getenv("PLOC_TEST_WRAPPED_EXECUTABLE");
        if (argc < 9 || strcmp(argv[6], "-p") || !wrapped || strcmp(argv[8], wrapped) ||
            !realpath(wrapped, resolved)) return 0;
    }
    size_t length = strlen(resolved_root);
    return !strcmp(resolved, "/usr/bin/true") ||
        (!strncmp(resolved, resolved_root, length) && resolved[length] == '/');
}

static int valid_utf8(const unsigned char *text) {
    while (*text) {
        unsigned char c = *text++;
        if (c < 0x80) continue;
        unsigned count; unsigned value, minimum;
        if (c >= 0xc2 && c <= 0xdf) { count = 1; value = c & 0x1f; minimum = 0x80; }
        else if (c >= 0xe0 && c <= 0xef) { count = 2; value = c & 0x0f; minimum = 0x800; }
        else if (c >= 0xf0 && c <= 0xf4) { count = 3; value = c & 7; minimum = 0x10000; }
        else return 0;
        while (count--) { if ((*text & 0xc0) != 0x80) return 0; value = (value << 6) | (*text++ & 0x3f); }
        if (value < minimum || value > 0x10ffff || (value >= 0xd800 && value <= 0xdfff)) return 0;
    }
    return 1;
}
static int bounded_string(const char *text, size_t size) {
    const char *end = memchr(text, 0, size);
    if (!end || end == text || !valid_utf8((const unsigned char *)text)) return 0;
    for (const char *tail = end + 1; tail < text + size; tail++) if (*tail) return 0;
    return 1;
}
static int registered_path(const char *path, uint64_t device, uint64_t inode, int directory) {
    char resolved[PATH_MAX]; struct stat info;
    if (!realpath(path, resolved) || strcmp(path, resolved) || lstat(path, &info) ||
        (uint64_t)info.st_dev != device || (uint64_t)info.st_ino != inode || (info.st_mode & 0022)) return 0;
    if (directory) return S_ISDIR(info.st_mode) && info.st_uid == getuid();
    return S_ISREG(info.st_mode) && info.st_nlink == 1 && (info.st_uid == getuid() || info.st_uid == 0) && access(path, X_OK) == 0;
}
static int registered_allowed(const ploc_registration_manifest *manifest, char **argv) {
    if (manifest->version != PLOC_REGISTRATION_VERSION || manifest->length != sizeof(*manifest) ||
        manifest->uid != getuid() || manifest->reserved || sizeof(*manifest) > PLOC_REGISTRATION_MAX ||
        !bounded_string(manifest->directory, sizeof(manifest->directory)) ||
        !bounded_string(manifest->executable, sizeof(manifest->executable)) ||
        !bounded_string(manifest->launcher, sizeof(manifest->launcher)) ||
        !bounded_string(manifest->mode, sizeof(manifest->mode)) ||
        strcmp(manifest->directory, argv[4]) || strcmp(manifest->executable, argv[5]) ||
        strcmp(manifest->launcher, argv[0]) || strcmp(manifest->mode, "--stdio-registered") || strcmp(manifest->mode, argv[1])) return 0;
    return registered_path(manifest->directory, manifest->directory_device, manifest->directory_inode, 1) &&
        registered_path(manifest->executable, manifest->executable_device, manifest->executable_inode, 0) &&
        registered_path(manifest->launcher, manifest->launcher_device, manifest->launcher_inode, 0);
}
static int read_registration(ploc_registration_manifest *manifest, long parent, long timeout) {
    size_t offset = 0; long long deadline = milliseconds() + timeout;
    while (offset <= sizeof(*manifest)) {
        long long remaining = deadline - milliseconds();
        if (remaining <= 0 || getppid() != parent) return 0;
        struct pollfd input = { .fd = PLOC_REGISTRATION_FD, .events = POLLIN };
        int result = poll(&input, 1, (int)remaining);
        if (result < 0 && errno == EINTR) continue;
        if (result <= 0) return 0;
        char tail;
        ssize_t count = read(PLOC_REGISTRATION_FD, offset == sizeof(*manifest) ? &tail : (char *)manifest + offset,
                             offset == sizeof(*manifest) ? 1 : sizeof(*manifest) - offset);
        if (count < 0 && errno == EINTR) continue;
        if (count == 0) return offset == sizeof(*manifest);
        if (count < 0 || offset == sizeof(*manifest)) return 0;
        offset += (size_t)count;
    }
    return 0;
}

int main(int argc, char **argv) {
    if (argc < 6 || (strcmp(argv[1], "--pty") && strcmp(argv[1], "--stdio") && strcmp(argv[1], "--stdio-registered"))) return 64;
    long parent = number(argv[2]), timeout = number(argv[3]);
    if (parent <= 1 || timeout < 1 || timeout > 5000 || getppid() != parent) return 77;
    int registered = !strcmp(argv[1], "--stdio-registered");
    ploc_registration_manifest manifest = {0};
    if (registered) {
        if (fcntl(PLOC_REGISTRATION_FD, F_SETFD, FD_CLOEXEC) ||
            !read_registration(&manifest, parent, timeout) || !registered_allowed(&manifest, argv)) return 77;
        close(PLOC_REGISTRATION_FD);
    } else if (!synthetic_allowed(argc, argv)) return 77;
    if (fcntl(PLOC_READY_FD, F_SETFD, FD_CLOEXEC) || fcntl(PLOC_GATE_FD, F_SETFD, FD_CLOEXEC)) return 126;
    signal(SIGPIPE, SIG_IGN); // This process only; restore the default before the CLI exec.
    if (getppid() != parent || setsid() < 0 || chdir(argv[4])) return 126;
    if (!strcmp(argv[1], "--pty") && ioctl(STDIN_FILENO, TIOCSCTTY, 0)) return 126;
    // No executable, user prompt or fixture side effect has run at this point.
    if (write(PLOC_READY_FD, "R", 1) != 1) return 125;
    long long deadline = milliseconds() + timeout;
    for (;;) {
        long long remaining = deadline - milliseconds();
        if (remaining <= 0) return 124;
        struct pollfd gate = { .fd = PLOC_GATE_FD, .events = POLLIN };
        int result = poll(&gate, 1, (int)remaining);
        if (result < 0 && errno == EINTR) continue;
        if (result < 0) return 126;
        if (!result) return 124;
        char go = 0;
        if (read(PLOC_GATE_FD, &go, 1) != 1 || go != 'G' || getppid() != parent) return 125;
        break;
    }
    if (registered && !registered_allowed(&manifest, argv)) return 77;
    close(PLOC_GATE_FD);
    close(PLOC_READY_FD);
    signal(SIGPIPE, SIG_DFL);
    execve(argv[5], &argv[5], environ);
    return 127;
}
