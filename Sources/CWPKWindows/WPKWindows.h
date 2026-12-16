#ifndef WPK_WINDOWS_H
#define WPK_WINDOWS_H

#include <stddef.h>
#include <stdint.h>

uint64_t wpk_win_milliseconds(void);
// Notify exactly once after a short delay, or return zero without scheduling.
typedef struct {
    void *context;
    void (*notify)(void *);
} wpk_win_tick;
int wpk_win_schedule_tick(const wpk_win_tick *tick);

typedef struct wpk_win_socket wpk_win_socket;
typedef void (*wpk_win_accept_callback)(void *context, uint32_t error, wpk_win_socket *socket);
typedef void (*wpk_win_io_callback)(void *context, uint32_t error, const uint8_t *bytes, uint32_t count);

// A successful accept transfers ownership of the client socket. Callbacks run once,
// even when submission fails or close cancels I/O. Byte buffers are valid during the callback.
// Swift supplies 16-byte-aligned storage. Keep sockets until all callbacks
// return and operations through their single completion. Add the read/write
// byte count to operation_size for the payload copied during submission.
size_t wpk_win_socket_size(void);
size_t wpk_win_operation_size(void);
wpk_win_socket *wpk_win_listen(void *storage, const char *host, uint16_t port, uint16_t *bound, uint32_t *error);
void wpk_win_accept(wpk_win_socket *socket, void *operation, void *destination, void *context, wpk_win_accept_callback callback);
void wpk_win_read(wpk_win_socket *socket, void *operation, uint32_t capacity, void *context, wpk_win_io_callback callback);
void wpk_win_write(wpk_win_socket *socket, void *operation, const uint8_t *bytes, uint32_t count,
                   void *context, wpk_win_io_callback callback);
// Claim a logical write across multiple partial I/O operations.
uint32_t wpk_win_socket_claim_writer(wpk_win_socket *socket);
void wpk_win_socket_release_writer(wpk_win_socket *socket);
void wpk_win_finish_rejection(wpk_win_socket *socket);
void wpk_win_socket_close(wpk_win_socket *socket);


typedef struct wpk_win_tls_identity wpk_win_tls_identity;
typedef struct wpk_win_tls_session wpk_win_tls_session;

size_t wpk_win_identity_size(void);
wpk_win_tls_identity *wpk_win_tls_identity_create(void *storage, const uint8_t *key, uint32_t size, int32_t *error);
int32_t wpk_win_tls_add_certificate(wpk_win_tls_identity *identity, const uint8_t *der, uint32_t size);
int32_t wpk_win_tls_acquire(wpk_win_tls_identity *identity);
void wpk_win_tls_identity_free(wpk_win_tls_identity *identity);

size_t wpk_win_session_size(void);
wpk_win_tls_session *wpk_win_tls_session_create(void *storage, int mode);
void wpk_win_tls_session_free(wpk_win_tls_session *session);

enum wpk_win_tls_result {
    WPK_WIN_TLS_OK,
    WPK_WIN_TLS_CONTINUE,
    WPK_WIN_TLS_INCOMPLETE,
    WPK_WIN_TLS_CLOSED,
    WPK_WIN_TLS_REHANDSHAKE,
    WPK_WIN_TLS_ERROR
};
typedef struct {
    enum wpk_win_tls_result result;
    int32_t error;
    uint32_t consumed;
    uint8_t *bytes;
    uint32_t count;
} wpk_win_tls_step;

// Handshake and shutdown tokens borrow session storage until the next call.
wpk_win_tls_step wpk_win_tls_handshake(wpk_win_tls_session *session, wpk_win_tls_identity *identity,
                                       uint8_t *input, uint32_t size);
wpk_win_tls_step wpk_win_tls_shutdown(wpk_win_tls_session *session, wpk_win_tls_identity *identity);
wpk_win_tls_step wpk_win_tls_decrypt(wpk_win_tls_session *session, uint8_t *input, uint32_t size);
int32_t wpk_win_tls_encrypt(wpk_win_tls_session *session, uint8_t *buffer, uint32_t capacity,
                            const uint8_t *plain, uint32_t size, uint32_t *used);
uint32_t wpk_win_tls_frame_capacity(wpk_win_tls_session *session);
uint32_t wpk_win_tls_message_capacity(wpk_win_tls_session *session);
// Return 2 for h2, 1 for http/1.1, or 0 if the negotiated protocol is unacceptable.
int wpk_win_tls_protocol(wpk_win_tls_session *session);

typedef struct wpk_win_file wpk_win_file;
wpk_win_file *wpk_win_file_open(const uint16_t *path, const uint16_t *root,
                               int64_t *modified, uint32_t *error);
uint32_t wpk_win_file_read(wpk_win_file *file, uint8_t *bytes, uint32_t size, uint32_t *read);
void wpk_win_file_close(wpk_win_file *file);

#endif
