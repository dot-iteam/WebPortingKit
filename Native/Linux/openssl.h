#include <openssl/ssl.h>
#include <openssl/pem.h>
#include <openssl/err.h>
enum { WPK_TLS_OPTIONS = SSL_OP_NO_COMPRESSION | SSL_OP_NO_RENEGOTIATION };
