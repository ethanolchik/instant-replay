#ifndef CPTY_H
#define CPTY_H
#include <sys/types.h>

/// Runs argv in a new pseudo-terminal. Returns the child pid, or -1. The master fd goes in *master.
pid_t cpty_spawn(char *const argv[], unsigned short rows, unsigned short cols, int *master);
void cpty_resize(int master, unsigned short rows, unsigned short cols);

int cpty_exit_code(int status);
#endif
