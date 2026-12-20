#ifndef WPK_OPENSSL_H
#define WPK_OPENSSL_H
#include <stddef.h>
#include <stdint.h>
// WPK-owned bindings to the operating system's OpenSSL. No bundled crypto implementation.
typedef struct wpk_tls_context wpk_tls_context;
typedef struct wpk_tls_session wpk_tls_session;
wpk_tls_context *wpk_tls_context_create(const uint8_t *key, size_t key_length, const uint8_t *certificates, size_t certificates_length, size_t certificate_count, int protocol_mode);
void wpk_tls_context_free(wpk_tls_context *context);
wpk_tls_session *wpk_tls_session_create(wpk_tls_context *context);
void wpk_tls_session_free(wpk_tls_session *session);
// Results: 1 completed, 0 closed, -2 needs input, -3 needs output, -1 fatal.
int wpk_tls_handshake(wpk_tls_session *session);
int wpk_tls_read(wpk_tls_session *session, uint8_t *bytes, size_t capacity, size_t *count);
int wpk_tls_write(wpk_tls_session *session, const uint8_t *bytes, size_t count, size_t *written);
int wpk_tls_feed(wpk_tls_session *session, const uint8_t *bytes, size_t count);
int wpk_tls_drain(wpk_tls_session *session, uint8_t *bytes, size_t capacity);
// ALPN result: 2 for h2, 1 for http/1.1, 0 for absent, -1 for invalid.
int wpk_tls_protocol(wpk_tls_session *session);
int wpk_tls_shutdown(wpk_tls_session *session);
#endif
