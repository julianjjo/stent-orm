// Compiled, never linked: fails if MYSQL_BIND is not laid out as mysql.blood writes it.
#include <mysql.h>
#include <stddef.h>
#define AT(field, n) _Static_assert(offsetof(MYSQL_BIND, field) == n, #field " moved")
AT(length, 0);
AT(is_null, 8);
AT(buffer, 16);
AT(error, 24);
AT(buffer_length, 64);
AT(buffer_type, 96);
_Static_assert(sizeof(MYSQL_BIND) == 112, "MYSQL_BIND changed size");
_Static_assert(sizeof(((MYSQL_BIND *)0)->buffer_type) == 4, "buffer_type changed size");
_Static_assert(MYSQL_TYPE_DOUBLE == 5 && MYSQL_TYPE_NULL == 6 && MYSQL_TYPE_LONGLONG == 8 &&
               MYSQL_TYPE_STRING == 254, "type codes changed");
