// Compiled, never linked: fails if the header does not match what stent_mysql.blood assumes.
#include <mysql.h>
#include <stddef.h>
#define AT(type, field, n) _Static_assert(offsetof(type, field) == n, #field " moved")
AT(MYSQL_BIND, length, 0);
AT(MYSQL_BIND, is_null, 8);
AT(MYSQL_BIND, buffer, 16);
AT(MYSQL_BIND, error, 24);
AT(MYSQL_BIND, buffer_length, 64);
AT(MYSQL_BIND, buffer_type, 96);
AT(MYSQL_FIELD, charsetnr, 108);
AT(MYSQL_FIELD, type, 112);
_Static_assert(sizeof(MYSQL_BIND) == 112, "MYSQL_BIND changed size");
_Static_assert(sizeof(((MYSQL_BIND *)0)->buffer_type) == 4, "buffer_type changed size");
_Static_assert(MYSQL_OPT_SSL_CA == 21 && MYSQL_OPT_SSL_MODE == 35 && SSL_MODE_REQUIRED == 3 &&
               SSL_MODE_VERIFY_IDENTITY == 5 && sizeof(enum mysql_ssl_mode) == 4, "TLS options changed");
_Static_assert(MYSQL_OPT_CONNECT_TIMEOUT == 0 && MYSQL_OPT_READ_TIMEOUT == 11 && MYSQL_OPT_WRITE_TIMEOUT == 12,
               "time limit options changed");
_Static_assert(CLIENT_FOUND_ROWS == 2, "CLIENT_FOUND_ROWS changed");
_Static_assert(MYSQL_TYPE_TINY == 1 && MYSQL_TYPE_SHORT == 2 && MYSQL_TYPE_LONG == 3 &&
               MYSQL_TYPE_FLOAT == 4 && MYSQL_TYPE_DOUBLE == 5 && MYSQL_TYPE_NULL == 6 &&
               MYSQL_TYPE_LONGLONG == 8 && MYSQL_TYPE_INT24 == 9 && MYSQL_TYPE_YEAR == 13 &&
               MYSQL_TYPE_TIMESTAMP == 7 && MYSQL_TYPE_DATE == 10 && MYSQL_TYPE_DATETIME == 12 &&
               MYSQL_TYPE_JSON == 245 && MYSQL_TYPE_NEWDECIMAL == 246 && MYSQL_TYPE_BLOB == 252 && MYSQL_TYPE_VAR_STRING == 253 && MYSQL_TYPE_STRING == 254,
               "type codes changed");
