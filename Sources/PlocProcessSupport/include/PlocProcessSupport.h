#ifndef PLOC_PROCESS_SUPPORT_H
#define PLOC_PROCESS_SUPPORT_H
#include <sys/types.h>
#include <stdint.h>
#include <stddef.h>

enum { PLOC_READY_FD = 3, PLOC_GATE_FD = 4, PLOC_REGISTRATION_FD = 5, PLOC_REGISTRATION_VERSION = 1, PLOC_REGISTRATION_MAX = 4096 };
typedef struct {
    pid_t pid;
    int input_fd, output_fd, error_fd, ready_fd, gate_fd;
} ploc_process;

// Creates no Swift fork child. The spawned executable is a single-threaded C launcher.
int ploc_spawn(const char *launcher, const char *executable, const char *directory,
               int pty, int gate_timeout_ms, char *const arguments[], char *const environment[],
               ploc_process *result);
// Local binary v1 manifest: same-host native layout, zero-initialized, bounded/NUL-terminated UTF-8 strings.
// Four strings bind launcher/mode as well as cwd/executable; paths must be canonical byte-for-byte.
typedef struct {
    uint32_t version, length, uid, reserved;
    uint64_t directory_device, directory_inode, executable_device, executable_inode;
    uint64_t launcher_device, launcher_inode;
    char directory[1024], executable[1024], launcher[1024], mode[32];
} ploc_registration_manifest;
int ploc_spawn_registered(const char *launcher, const char *executable, const char *directory,
               int gate_timeout_ms, const ploc_registration_manifest *manifest,
               char *const arguments[], char *const environment[], ploc_process *result);
int ploc_exit_code(int status);
#endif
