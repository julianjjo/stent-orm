# Connecting stent-orm to a framework

As of December 2026 we know of no web framework for this Blood (`jkindrix/blood`), so there is no
ready-made integration. The packages that exist for `anomalyco/blood` are for another language with
the same name, and do not work here. This guide is for the framework or server that you have or write.

The application only sees `db: &mut dyn Database`, so all that a framework needs is a function that
gets one to each request. [`example/web.blood`](../example/web.blood) is a whole program that does it,
with a tiny HTTP server in the place of the framework. The tests run it.

## 1. The application does not know the framework

Your functions take a `Database` and what they need, and return a `Result`:

```blood
pub fn sell_last(db: &mut dyn Database, sku: &String) -> Result<bool, DbError> { ... }
```

They can then run behind any framework, from a command line, and in a test with a fake `Database` and
no server, as in [`example/shop_test.blood`](../example/shop_test.blood).

## 2. One pool for each process

Make it when the process starts. It opens nothing until the first request, so it can be made before a
`fork`.

```blood
fn open(db: &mut Postgres) -> Result<i64, DbError> { db.connect("host=db.example.com dbname=app") }

let mut pool: Pool<Postgres> = stent_pool.new(10, stent_postgres.new, open);
```

**Neither the pool nor anything else of the ORM can be shared between threads.** If the framework uses
several, all the database work has to be in one of them. To use several cores, run several processes.

With SQLite there is no pool: open one connection and pass it as `&mut db as &mut dyn Database`.

## 3. One connection for each request

`pool.run` lends a clean connection and takes it back whatever happens. This is the part to write for
each framework: turn its request into yours, and your answer into its own.

```blood
fn handle(db: &mut dyn Database, r: &Request) -> Result<Response, DbError> {
    let mut log: Logged = stent_log.new(db, 200, write); // optional: the slow queries
    route(&mut log as &mut dyn Database, r)
}

let done: Result<Response, DbError> = pool.run(&request, handle);
```

If the framework calls you before and after each request, and not with a function around it, use
`pool.take` before and `pool.give_back` after, also when the request fails.

In a loop of your own, put `stent.enter()` before each request and `stent.leave()` after it, or the
process grows with each one. [Memory](README.md#memory) says what else to free.

## 4. Errors

| `DbError` | A good HTTP status |
|---|---|
| `Duplicate` | 409 |
| `Constraint` | 422 |
| `Conflict`, `Connection` | 503 |
| `Timeout` | 504 |
| `Mismatch`, `BadQuery`, `Other` | 500: it is a mistake of the program |

Do not send `message()` to the client. It can have data of other people, such as the address that was
already taken. Write it to your own log.

For a transaction that can meet others, `stent_retry.transaction` tries again after a `Conflict`.
Whatever cannot be undone, such as an email, goes after it.

## 5. Before you blame the framework

Blood compiles these two, and they fail when they run:

- **Passing a function that is defined further down in the file.** Define `handle` before the function
  that gives it to `pool.run`, and the same for the functions that you give to the framework.
- **Calling a method of a `&mut dyn Database` that is in a struct**, such as the context of a request.
  Put it in a variable first: `let db: &mut dyn Database = context.db;`.

Run `bash check_calls.sh main.blood` before each build too. It finds calls in two files that the compiler
would mix up without a warning, and the files of a framework are also part of your program.

A closure that captures variables does not work either, so what `handle` needs goes in the request.

## Plugging in something else

`Database` has five methods: `dialect`, `execute`, `query`, `transaction` and `message`. Whatever
implements them is a database for the ORM. `stent_log.blood` is an example that goes around another
one, to copy for metrics or traces. A driver for another database should pass `contract.blood`.
