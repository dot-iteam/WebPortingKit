#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netdb.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <pthread.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>

// Expose Linux's atomic accept without enabling GNU transparent unions.
#ifndef __USE_GNU
extern int accept4(int, struct sockaddr *, socklen_t *, int);
#endif
