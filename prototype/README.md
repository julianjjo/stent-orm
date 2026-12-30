# Prototype: Blood talking to SQLite, MySQL and PostgreSQL

`sqlite.blood`, `mysql.blood` and `postgres.blood` run the same demo: open a connection, create a
table, insert with bound parameters and query. They call `libsqlite3`, `libmysqlclient` and `libpq`
directly through Blood's FFI, with no C shim. `common.blood` holds the model and the string helpers they share.

SQLite:

```
docker build -t stent-proto prototype
docker run --rm stent-proto
```

MySQL and PostgreSQL, against throwaway MySQL 8.4 and PostgreSQL 17 servers in Docker. The last
command removes the servers:

```
docker compose -f prototype/compose.yml run --build --rm check
docker compose -f prototype/compose.yml run --build --rm check-postgres
docker compose -f prototype/compose.yml down
```

Each `check*.sh` compares its program's output and reads the data back with the database's own CLI.
`check_mysql.sh` and `check_postgres.sh` drop the `users` table first, so do not point them at a
database you care about.
Tested with Blood `3ceccbd` (2026-12-12), Linux x86-64, SQLite 3.45.1, libmysqlclient 8.0.46,
libpq 16.16.

## Tests

```
docker compose -f prototype/compose.yml run --build --rm unit
docker compose -f prototype/compose.yml down
```

runs every `#[test]` function in the `*_test.blood` files and fails if they run less than 90% of the
lines of `common.blood`, `sqlite.blood`, `mysql.blood` and `postgres.blood`, without counting `demo`
and `main`. It lists the lines that did not run. The minimum is `MIN_COVERAGE` in `compose.yml`.

Only the `*_server_test` files need a server. To run the rest, or the ones you name, with no minimum:

```
docker run --rm stent-proto bash unit.sh
docker run --rm stent-proto bash unit.sh sqlite_test
```

`unit.sh` explains why it does not use `blood test`, and how it measures coverage.

## How MySQL differs from SQLite

- Parameters and result columns go through an array of `MYSQL_BIND` structs. `mysql.blood` writes
  them by offset, and `mysql_layout.c` makes the check fail if the installed header disagrees.
  The same offsets match MariaDB Connector/C 10.11, but only the header was checked, not a server.
- Closing a statement clears the client's error text, so `Conn` keeps a copy.
- The client reads one bind per `?` without knowing how many there are, so `run` checks the count.

## How PostgreSQL differs from both

- Placeholders are `$1, $2`, not `?`. A shared API has to generate them per database.
- Values and results are text by default. `postgres.blood` asks for the binary format both ways, so
  numbers are never printed and parsed back. Binary numbers are big-endian and have to be reversed.
- Binary results carry no conversion: an `INT` column arrives as 4 bytes, not 8. `select_users`
  compares the column types with the model and returns an error if they differ.
- Error codes (SQLSTATE) contain letters, such as `42P01`, so they do not fit the `i32` code the
  other two return. `Conn` keeps the SQLSTATE as text next to the message.
- The whole result is in memory when the query returns; the other two read row by row.
- The server checks the number of parameters, so the program does not have to.

## Blood bugs found

None of them is listed in its `KNOWN_LIMITATIONS.md`. All three compile without a warning.

**1. `?` does not propagate errors.** The program carries on as if nothing happened. In
`mir_lower_expr.blood`, `lower_try_expr` is marked as "simplified" and only evaluates the expression.

```blood
fn fail() -> Result<i32, i32> { Result.Err(42) }
fn b() -> Result<i32, i32> { fail()?; println_str("still running"); Result.Ok(0) }  // prints "still running"
```

**2. `Err` is read with the type of `Ok`.** If `Ok` is smaller, the error is truncated.
`Result<i32, String>` returns an empty string and `Result<i32, i64>` loses the upper 32 bits.
`Result<String, String>` and `Result<T, i32>` worked in the tests.

**3. A literal cast to a pointer is cut to 32 bits.** `0xFFFFFFFFFFFFFFFF as *const u8`
gives `0xFFFFFFFF`. Going through an `i64` variable avoids it.

## What constrains the ORM's design

| Limit | Consequence |
|---|---|
| Bugs 1 and 2 | Errors are `i32` codes, with an explicit `match`. The text, and PostgreSQL's SQLSTATE, are kept with the connection. |
| With `T: Trait`, `T.from_row()` does not compile | The model is passed as a value (`&T`) or as a function `fn(...) -> T`. Both worked. |
| An effect cannot return more than 8 bytes (E0806) | Rows cannot come back through `perform`; a `&mut` parameter is needed. |
| `linear` detects a connection left open, but not when an early `return` skips the close | It helps, but does not guarantee the close. |
| There is no way to declare which library to link | Whoever uses the ORM has to configure linking (see `Dockerfile`). |
| `String` cannot be built from bytes | Copying text from the database requires writing over its buffer (`copy_str`). |
| The published compiler is Linux x86-64 only | Windows needs Docker or WSL. |

Generics (`Repo<T>`), chained methods with `&mut self` and an imported module containing the
`bridge` also worked.
