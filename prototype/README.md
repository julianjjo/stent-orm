# Prototype: Blood talking to SQLite

`sqlite.blood` opens a database, creates a table, inserts with bound parameters and queries.
It calls `libsqlite3` directly through Blood's FFI, with no C shim.

```
docker build -t stent-proto prototype
docker run --rm stent-proto
```

`check.sh` compares the program's output and reads the file back with the `sqlite3` CLI.
Tested with Blood `3ceccbd` (2026-12-12), Linux x86-64, SQLite 3.45.1.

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
| Bugs 1 and 2 | Errors are `i32` codes, with an explicit `match`. The text is requested from the connection. |
| With `T: Trait`, `T.from_row()` does not compile | The model is passed as a value (`&T`) or as a function `fn(...) -> T`. Both worked. |
| An effect cannot return more than 8 bytes (E0806) | Rows cannot come back through `perform`; a `&mut` parameter is needed. |
| `linear` detects a connection left open, but not when an early `return` skips the close | It helps, but does not guarantee the close. |
| There is no way to declare which library to link | Whoever uses the ORM has to configure linking (see `Dockerfile`). |
| `String` cannot be built from bytes | Copying text from SQLite requires writing over its buffer (`copy_str`). |
| The published compiler is Linux x86-64 only | Windows needs Docker or WSL. |

Generics (`Repo<T>`), chained methods with `&mut self` and an imported module containing the
`bridge` also worked.
