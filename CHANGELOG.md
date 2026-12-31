# Changelog

Blood has no packages, so a version is the files of [`stent/`](stent) at its tag. `stent.VERSION` says
which one a program has. Until 1.0, a new minor version (0.2.0) can change the API, and says here what to
change in a program. A new patch version (0.1.1) only fixes.

## 0.1.0

The first version, for the Blood compiler pinned in [`prototype/Dockerfile`](prototype/Dockerfile), on
Linux x86-64.

- **Models**: any struct is a model with one line for each field, also for part of the columns of a table.
  The same code runs on SQLite, MySQL and PostgreSQL.
- **Columns**: integers, floating point, booleans, text, binary, dates, times in UTC, exact decimals, UUID
  and JSON. Any of them can be `NULL`.
- **Queries**: find, insert, update and delete, with AND, OR and IN, order and limit. Generated ids,
  counting, and many rows in one insert. Plain SQL with parameters for the rest.
- **Relations**: rows of other tables inside a model, such as a user with their orders, without a query for
  each one.
- **Transactions**, and starting them again after a deadlock if you ask for it.
- **Migrations**: changes to the tables, applied once and in order, also with several processes.
- **Connections**: a pool for MySQL and PostgreSQL, required TLS with the server's identity checked, and time
  limits.
- **For programs that run for months**: memory that does not grow, the same errors on the three databases,
  and an optional log of slow queries without their values.
- **`check_calls.sh`**, to run before each build: it finds calls that the compiler would mix up without a
  warning.
- A [guide](stent/FRAMEWORKS.md) to connect it to a framework.

Known limits:

- Blood is a pre-release research compiler. "What Blood does not allow" in
  [`stent/README.md`](stent/README.md) lists what to watch, and some of it only fails when the program runs.
- Nothing of the ORM can be shared between threads: use several processes.
