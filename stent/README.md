# stent-orm

Define your own models, and use them on SQLite, MySQL and PostgreSQL with the same code.

It is early: there are no migrations or relations yet.

## Models

A model is any struct plus one function, with one line per field:

```blood
mod stent;
use stent.{Model, Fields, col, opt};

pub struct Product { pub sku: String, pub price: f64, pub stock: i64, pub weight: Option<f64> }

impl Model for Product {
    fn table(&self) -> &str { "products" }
    fn map(&self, f: &mut Fields) -> Product {
        Product {
            sku: col(f, "sku", &self.sku),
            price: col(f, "price", &self.price),
            stock: col(f, "stock", &self.stock),
            weight: opt(f, "weight", &self.weight), // can be NULL
        }
    }
}
```

The same function reads and writes. A forgotten field does not compile. `map` must do nothing but
this: reading a field's value in it crashes, because there is no value yet when rows are read.

A DTO is a model with fewer columns of the same table. `find` selects only those, and `update` sets
only those.

## Column types

| Blood | SQLite | MySQL | PostgreSQL |
|---|---|---|---|
| `i32`, `i64` | `INTEGER` | any integer except unsigned 64-bit over 2^63 | `SMALLINT`, `INTEGER`, `BIGINT` |
| `f64` | `REAL` | `FLOAT`, `DOUBLE` | `DOUBLE PRECISION` |
| `bool` | `BOOLEAN` (0 or 1) | `BOOLEAN` (0 or 1) | `BOOLEAN` |
| `String` | `TEXT` | `CHAR`, `VARCHAR`, `TEXT` | `CHAR`, `VARCHAR`, `TEXT` |
| `Vec<u8>` | `BLOB` | `BINARY`, `VARBINARY`, `BLOB` | `BYTEA` |
| `Date` | `DATE` (text) | `DATE` | `DATE` |
| `Timestamp` | `DATETIME` (text) | `DATETIME(6)`, `TIMESTAMP(6)` | `TIMESTAMP`, `TIMESTAMPTZ` |
| `Decimal` | **`TEXT`** | `DECIMAL` | `NUMERIC` |

Any of them can be an `Option`, with `opt`. A column of another type is `DbError.Mismatch`.

```blood
let price: Decimal = Decimal { units: 1990, scale: 2 };  // 19.90
let typed: Option<Decimal> = stent.parse_decimal("19.90");
let cents: Option<i64> = price.units_at(2);              // to do sums; never rounds
let born: Option<Date> = stent.date(2024, 2, 29);        // None if there is no such day
let expires: Timestamp = Timestamp { micros: stent.now().micros + 300 * 1000000 };
println_str(expires.to_text().as_str());                 // 2026-12-30 14:05:00.250000
```

- **`Timestamp` is always UTC**, with microseconds. The drivers set the connection to UTC, so that
  `now()` and `CURRENT_TIMESTAMP` are too. In MySQL, `DATETIME` without `(6)` rounds to seconds.
- **`Decimal` is exact**, with up to 18 digits. Blood has no decimal type, so it is an `i64` and
  the number of decimals. A stored number with more digits is `Mismatch`. When writing, MySQL and
  PostgreSQL round to the decimals of the column, as always.
- **SQLite has no exact decimals.** Declare the column `TEXT`: in a `DECIMAL` one SQLite keeps
  19.90 as floating point, and reading it is `Mismatch`. `eq` and `ne` work, `lt`, `le`, `gt` and
  `ge` are `BadQuery`, and `order_by` sorts it as text, where 9 goes after 10. If you need
  those, store the units in an `i64`.
- Dates go from year 1 to 9999.

## Operations

```blood
let mut q: Query = all();
q.filter(ge("price", &10.0)).filter(not_null("weight")).order_by("sku").limit(20);

let found: Result<Vec<Product>, DbError> = stent.find(db, &q);
let added: Result<i64, DbError> = stent.insert(db, &product);
let changed: Result<i64, DbError> = stent.update(db, &Stock { stock: 0 }, &q2);
let removed: Result<i64, DbError> = stent.delete(db, "products", &q2);
```

Comparisons are `eq`, `ne`, `lt`, `le`, `gt`, `ge`, `is_null` and `not_null`, joined with AND.
`&all()` alone means every row, also in `update` and `delete`. Struct literals cannot go inside the
head of a `match`: Blood does not parse it, so give them a name first.

`insert`, `update` and `delete` return how many rows they inserted, matched or deleted. A row that
already had the new values counts, on the three databases. So "do this only once" is an update with
a condition, and checking that it returned 1.

For anything else there is `db.execute(sql, &params)` and `db.query(sql, &params)`, where the
placeholders are the database's own.

Values never go into the SQL. Table and column names do, so they are quoted and can only have
ASCII letters, digits and `_`; anything else is `DbError.BadQuery`.

## Transactions

```blood
fn pay(db: &mut dyn Database, order: &Order) -> Result<i64, DbError> { ... }

let paid: Result<i64, DbError> = stent.transaction(db, &order, pay);
```

Everything `pay` did is kept if it returns `Ok`, and undone if it returns `Err`. It must be a plain
function, and `order` can be any type with what it needs: a Blood closure that captures variables
corrupts memory when it is called this way.

An error can end the transaction before `pay` does, such as a deadlock in MySQL or any error in
PostgreSQL. If `pay` hides it and returns `Ok`, the result is still an error and nothing is saved.
Transactions do not nest. `CREATE TABLE` and the like commit the transaction in MySQL.

### Doing something only once

[`example/otp.blood`](../example/otp.blood) accepts a one-time code once, however many requests
bring it at the same time. The condition goes in the `update`:

```blood
unused.filter(eq("id", &login.code_id)).filter(eq("used", &false)).filter(gt("expires_at", &stent.now()));
match stent.update(db, &use_it, &unused) {
    Result.Ok(rows) => { if rows != 1 { return Result.Ok(false); } }
```

Reading the code first and marking it afterwards is not safe, not even in a transaction.
`otp_race.sh` checks this with eight processes on each database.

## Connection pool

`stent_pool.blood` keeps connections to MySQL or PostgreSQL open to use them again:

```blood
fn open(db: &mut Postgres) -> Result<i64, DbError> { db.connect("host=db.example.com dbname=app") }

let mut pool: Pool<Postgres> = stent_pool.new(10, stent_postgres.new, open);
let sold: Result<bool, DbError> = pool.run(&sku, shop.sell_last);
```

`run` calls any function that gets a `&mut dyn Database`, like `stent.transaction` does, so
application code does not change. [`example/pooled.blood`](../example/pooled.blood) is a whole
program.

- **A connection always comes back**, also when the function returns an error, and it comes back
  clean: without open transactions, locks, temporary tables or changed settings.
- **A transaction left open is rolled back**, and `run` returns an error even if the function said
  `Ok`. On MySQL that is only noticed if it was started with `transaction`, and not with SQL.
- **A dead connection is replaced**: each one is checked before it is used. If it dies while the
  function runs, that call fails with `Connection`, and the next one gets another. `run` does not
  try again by itself, because it cannot know what was already saved.
- This costs some extra round trips to the server per `run`, so put a whole request in one.
- `take` and `give_back` are for programs that attend to several requests at once in one thread.
  With `max` connections in use, `take` returns an error, as nobody could give one back while it
  waits. Never use a connection after `give_back`: Blood compiles it, and it would be another
  request's.

**It is not safe to share between threads**, and no lock would make it so: the runtime of Blood
tracks memory in a table that is not safe with several threads, so this is true of the whole ORM.
To use several cores, run several processes, each with its pool. The server then gets up to `max`
connections from each one. The pool opens nothing until the first `run`, so it can be made before a
`fork`, but not used.

SQLite has no pool: opening a file is cheap, and it has a single writer anyway. Keep one connection
open.

## Errors

`Duplicate`, `Constraint`, `Conflict` (try again), `Connection`, `Mismatch` (the column does not
hold what the model says), `BadQuery` and `Other` mean the same on every database. `db.message()`
has the text.

## Encrypted connections

By default, the clients of MySQL and PostgreSQL encrypt if the server offers it, and otherwise
send everything in plain text without saying so. `set_tls`, before `connect`, makes that an error:

```blood
let mut db: Postgres = stent_postgres.new();
db.set_tls(Tls.Verified(text("/etc/myapp/db-ca.pem")));
let r: Result<i64, DbError> = db.connect("host=db.example.com dbname=app user=app");
```

| | Someone who listens | Someone who poses as the server |
|---|---|---|
| `Tls.Preferred`, the default | Can read everything if there is no TLS | Can read and change everything |
| `Tls.Encrypted` | Cannot read | Can read and change everything |
| `Tls.Verified(ca_file)` | Cannot read | Cannot connect |

**Use `Verified` for anything that matters, such as logins.** `Encrypted` does not check who
answers. `Verified` needs the certificate of the authority that signed the server's, which managed
databases let you download, and `connect` must use the host name that the server's certificate has.

If the connection cannot be what you asked for, `connect` returns `DbError.Connection`. In
PostgreSQL, `set_tls` wins over `sslmode` in the connection text and in the environment. A Unix
socket is not encrypted, so PostgreSQL refuses it with both. SQLite has no connection to protect.

## Frameworks, pools and tests

Application code receives `db: &mut dyn Database` and never names a database. `Database` is a trait
with five methods: `dialect`, `execute`, `query`, `transaction` and `message`. Implement it to plug the ORM into a
framework, add logging, or fake the database in a test.

[`example/`](../example) shows it: `shop.blood` is the application, `main.blood` runs it on the
three databases, and `shop_test.blood` tests it with none.

To store your own type in a column, implement `Column` for it.

## Using it

Blood has no packages: copy `stent.blood` and the driver you need next to your program, and link
the client library as [`prototype/Dockerfile`](../prototype/Dockerfile) does. Build with
`blood build --no-parallel`: see below.

## Tests

```
docker compose -f stent/compose.yml run --build --rm test
docker compose -f stent/compose.yml down -v
```

`contract.blood` is what every driver must do, and runs on each database. A new driver should pass
it.

## What Blood does not allow

Found with the compiler pinned in the Dockerfile:

- **Generating `map` from the struct.** User macros do not work in imported modules, even when the
  module defines them, and `derive` only knows the language's own traits.
- **Calling `T.function()` on a type parameter.** Only methods on a value work, so `find` calls
  them on a reference to nowhere that is never read (`only_type` in `stent.blood`).
- **Checking `T: Column` in a method, or inside `Option<T>`.** The program compiles and crashes
  when called. That is why `col` and the comparisons are functions, where it is checked. `opt`
  cannot be: with a type that has no `Column`, it crashes the first time the model is used.
- **`Result<(), E>`.** `Err` always comes back as the first variant, so operations return a number.
- **Building a larger program in parallel.** Over some 200 functions, the compiler can lose the
  methods of a `dyn Database`, and the build fails in `llc`. `--no-parallel` avoids it.
- **Calling the methods of a generic type from another generic function.** The build fails in `llc`,
  so whatever uses a `Pool` names its driver.
- **Constants in generic functions.** Depending on the rest of the program, the compiler may not find
  them (`E0801`), so the ORM has none there.
- **Type errors in an imported module's functions** are only warnings. `test.sh` turns them into
  failures; do the same in your build.
