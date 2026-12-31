# stent-orm

Define your own models, and use them on SQLite, MySQL and PostgreSQL with the same code.

It is early: its API can still change.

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
| `Uuid` | `TEXT` | `CHAR(36)` | `UUID` |
| `Json` | `TEXT` | `JSON` | `JSONB`, `JSON` |

Any of them can be an `Option`, with `opt`. A column of another type is `DbError.Mismatch`.

```blood
let price: Decimal = Decimal { units: 1990, scale: 2 };  // 19.90
let typed: Option<Decimal> = stent.parse_decimal("19.90");
let cents: Option<i64> = price.units_at(2);              // to do sums; never rounds
let born: Option<Date> = stent.date(2024, 2, 29);        // None if there is no such day
let expires: Timestamp = Timestamp { micros: stent.now().micros + 300 * 1000000 };
println_str(expires.to_text().as_str());                 // 2026-12-30 14:05:00.250000
let id: Uuid = stent.new_uuid();                         // or parse_uuid, from a text
let extra: Json = Json { text: text("{\"color\": \"red\"}") };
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
- **`new_uuid` is all by chance** (version 4), so it says nothing about when or where it was made. In
  MySQL and SQLite a `Uuid` is always written as text in lower case. In a `BINARY(16)` column of MySQL,
  inserting one is an error and a filter finds nothing.
- **`Json` is the text of the document**, and your program reads and writes what is in it. MySQL and
  PostgreSQL refuse what is not JSON. SQLite takes anything, unless the column has
  `CHECK (json_valid(data))`. `JSON` in MySQL and `JSONB` give it back with other spaces and order.
- A `Json` cannot be in a condition: that is `BadQuery`, because the databases do not agree on when two
  documents are equal. For what is inside one, write the SQL with `db.query`.

## Relations

A field can be the rows of another table. `many` is a list of them, and `one` the only one there is, if
any:

```blood
use stent.{Model, Fields, col, many, one};

pub struct UserOrders { pub name: String, pub orders: Vec<Order> }

impl Model for UserOrders {
    fn table(&self) -> &str { "users" }
    fn map(&self, f: &mut Fields) -> UserOrders {
        UserOrders {
            name: col(f, "name", &self.name),
            orders: many(f, "user_id", "id", &self.orders), // the orders whose user_id is this id
        }
    }
}
```

In `Order`, a field `buyer: Option<Buyer>` would be `one(f, "id", "user_id", &self.buyer)`: the column of
the other table always goes first. [`example/orders.blood`](../example/orders.blood) has both.

- **A `find` takes one query for each table, and not one for each user.** With many users, it asks for the
  orders of 500 at a time. Put an index on `user_id`.
- **They are read only if the model has them.** For users without orders, use a DTO without that field.
- **They can go inside others**, up to 8 levels. For roles that many users share, put a `many` of the table
  that joins them, with a `one` of the role inside. A model cannot contain itself, not even through others:
  that is `BadQuery`. Use a DTO for the inner one.
- **The conditions and the limit of the `find` are for the users**, and each one comes with all its orders,
  sorted by the first column of their model. To filter the orders, `find` them on their own, with `is_in` and the ids of the users.
- **`insert`, `insert_id`, `insert_many` and `update` do not save them.** If the model has some inside, it is `BadQuery`, and nothing is
  saved.
- Without orders, the list is empty. A NULL key, or one of a row that does not exist, is an empty list or
  `None`. Two rows for a `one` are `Mismatch`.
- The key can be an integer, a text, a `Uuid`, a binary or a date, and the two columns must have the same type. If the
  database takes two keys as equal but they are not the same, such as `a` and `A` in MySQL, it is `Mismatch`.
- They are separate queries, so something saved between them by others can show in one and not in the other.
- `free_rows` frees them too.

## Operations

```blood
let mut q: Query = all();
q.filter(ge("price", &10.0)).filter(not_null("weight")).order_by("sku").limit(20);

let found: Result<Vec<Product>, DbError> = stent.find(db, &q);
let added: Result<i64, DbError> = stent.insert(db, &product);
let changed: Result<i64, DbError> = stent.update(db, &Stock { stock: 0 }, &q2);
let removed: Result<i64, DbError> = stent.delete(db, "products", &q2);
let how_many: Result<i64, DbError> = stent.count(db, "products", &q2);
let id: Result<i64, DbError> = stent.insert_id(db, &new_user, "id");
let loaded: Result<i64, DbError> = stent.insert_many(db, &products); // a Vec<Product>
```

Comparisons are `eq`, `ne`, `lt`, `le`, `gt`, `ge`, `is_null`, `not_null` and `is_in`. Each `filter` is
joined to the others with AND, and `or` and `and` make one condition of two:

```blood
// (stock = 0 OR (price > 100 AND weight IS NULL)) AND sku IN (...)
q.filter(or(eq("stock", &0), and(gt("price", &100.0), is_null("weight"))));
q.filter(is_in("sku", &skus)); // a Vec<String>
```

An `or` is always in parentheses, so it never reaches more rows than the other filters allow.
`is_in` with an empty list is no row, also in `update` and `delete`.

`&all()` alone means every row, also in `update` and `delete`. Struct literals cannot go inside the
head of a `match`: Blood does not parse it, so give them a name first.

`insert`, `update` and `delete` return how many rows they inserted, matched or deleted. A row that
already had the new values counts, on the three databases. So "do this only once" is an update with
a condition, and checking that it returned 1.

A negative `limit` is `BadQuery`, so that a wrong calculation does not become "every row".

**MySQL compares texts without case or accents**, unless the column says otherwise: `eq("code", ...)` with
`ana` also finds `ANA` and `Aná`, and a unique key takes them for the same. SQLite and PostgreSQL do
not. If it matters, as in codes and tokens, declare the column with an exact comparison, such as
`code VARCHAR(40) COLLATE utf8mb4_bin`.

Values never go into the SQL. Table and column names do, so they are quoted and can only have
ASCII letters, digits and `_`; anything else is `DbError.BadQuery`.

`count` takes no order or limit. To show a page and the total, count first and then add them to the
same query.

### Generated ids

`insert_id` returns the id that the database gave to the new row. The model must leave that column
out, so it is a DTO, and the last argument says its name:

```blood
pub struct NewUser { pub name: String } // users has an id that the database generates

let id: Result<i64, DbError> = stent.insert_id(db, &NewUser { name: text("Ana") }, "id");
```

It works with `INTEGER PRIMARY KEY` in SQLite (3.35 or later), `AUTO_INCREMENT` in MySQL and `SERIAL`
or `IDENTITY` in PostgreSQL. If the database gives no integer, it is `Mismatch`, but **the row is already
there**: use a transaction if that matters. MySQL always returns its `AUTO_INCREMENT` column, whatever
the name says.

### Many rows at once

`insert_many` inserts all the rows or none, and returns how many. It puts as many as it can in each
statement. SQLite takes 32766 values in one, and MySQL and PostgreSQL 65535, counting one for each
column of each row. If they do not fit in one, it uses a transaction.

- **Inside a transaction of yours**, return its error, as with any other. If you hide it, some of the rows
  can be saved.
- It does not return the generated ids, because not every database says which is of which row. If you
  need them, call `insert_id` for each row in a transaction.
- A query with more values than that, such as an `is_in` with a very long list, is `BadQuery`.
  `stent.max_params(&db.dialect())` is the limit.

### Other SQL

For anything else there is `db.execute(sql, &params)` and `db.query(sql, &params)`, where the
placeholders are the database's own.

### What the drivers ask the database for

So that wrong data is an error on the three databases, and not something that you find out later:

- **MySQL: the strict mode.** Without it, a text that is too long is cut and a number that does not fit is
  changed, with no error. The rest of the server's `sql_mode` stays.
- **SQLite: foreign keys.** It ignores them unless each connection turns them on. `DROP TABLE` then also
  deletes the children declared `ON DELETE CASCADE`. To rebuild a table, run
  `PRAGMA foreign_keys = OFF` before, outside a transaction, and `ON` after. [Migrations](#migrations)
  do it for you.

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

### Trying again after a conflict

When two transactions block each other, the database undoes one of them, with `Conflict`. It is
normal with several users, and the answer is to do the whole transaction again. `stent_retry.blood`
does it:

```blood
let paid: Result<i64, DbError> = stent_retry.transaction(db, 3, &order, pay); // 3 attempts at most
```

**`pay` can run several times**, so it must only do what a rollback undoes. Send the email after it
returns `Ok`, not inside. That is why `stent.transaction` never tries again by itself.

- Only `Conflict` is tried again: a deadlock, a lock that took too long, or two serializable
  transactions that cannot both be done. In all of them the database kept nothing.
- `Connection` is not, because a `COMMIT` that was cut may have been done, and `pay` would be done
  twice. Neither is `Timeout`: what was too slow once would most likely be too slow again.
- It waits between attempts, from 10 ms up to about a second. If the conflict was a lock that took
  too long, each attempt can also wait for the whole limit.
- If all of them fail, the result is the last `Conflict`.

### Doing something only once

[`example/otp.blood`](../example/otp.blood) accepts a one-time code once, however many requests
bring it at the same time. The condition goes in the `update`:

```blood
unused.filter(eq("id", &login.code_id)).filter(eq("used", &false)).filter(gt("expires_at", &stent.now()));
let updated: Result<i64, DbError> = stent.update(db, &use_it, &unused);
unused.clear();
match updated {
    Result.Ok(rows) => { if rows != 1 { return Result.Ok(false); } }
```

Reading the code first and marking it afterwards is not safe, not even in a transaction.
`otp_race.sh` checks this with eight processes on each database.

## Migrations

The changes to the tables go in a list, in order. The database remembers which ones it has, in the
table `stent_migrations`, and `run` applies the rest:

```blood
mod stent_migrate;
use stent_migrate.{Migrations};

pub fn migrations() -> Migrations {
    let mut m: Migrations = stent_migrate.new();
    m.add("0001_users")
        .sql("CREATE TABLE users(id BIGINT PRIMARY KEY, name VARCHAR(100) NOT NULL)");
    m.add("0002_user_email")
        .sql("ALTER TABLE users ADD COLUMN email VARCHAR(100)")
        .sql("CREATE UNIQUE INDEX users_email ON users(email)");
    m
}

let applied: Result<i64, DbError> = stent_migrate.run(db, &migrations());
```

It returns how many it applied, and 0 if there was nothing to do, so it can run each time that the
application starts. [`example/migrate.blood`](../example/migrate.blood) is a whole program.

- **Each `sql` is one statement.** `sqlite`, `mysql` and `postgres` instead of `sql` are only for that
  database. A migration with nothing for the current one counts as applied.
- **Several processes can run it at once.** One applies each migration and the others wait, up to 60
  seconds without progress, or what `m.set_wait(seconds)` says. Then the error is `Conflict`.
- **Add at the end, and never change one that was applied.** Changing its SQL, even a space, renaming
  it, or putting a new one before it is `Mismatch`, and nothing is applied. To undo something, add
  another migration.
- An older version of the program, without the newest migrations, still starts.
- If the tables exist already, start with a migration that makes them with `IF NOT EXISTS`.
- **Time limits apply**, also here. Give the connection a longer one, or none, with `set_timeouts(10, 0)`.

### If one fails

`run` stops there. `db.message()` says which statement failed, why, and what was saved:

| | What was saved | The next `run` |
|---|---|---|
| SQLite, PostgreSQL | Nothing of that migration | Starts it again |
| MySQL | **The statements before the one that failed**: MySQL cannot undo a `CREATE` or an `ALTER` | Goes on from the one that failed, which you can correct |
| MySQL, if the program or the connection ended in the middle | **It is not known**: the server may have finished the statement | Is an error until you look. The message has the SQL for each case |

So in MySQL, prefer migrations of one statement.

### Changing a table in SQLite

SQLite can add, rename and drop a column, and little else. For the rest, make another table, copy the
rows, drop the first one and rename, in that order:

```blood
m.add("0003_required_email")
    .sqlite("CREATE TABLE users_new(id BIGINT PRIMARY KEY, name TEXT NOT NULL, email TEXT NOT NULL)")
    .sqlite("INSERT INTO users_new(id, name, email) SELECT id, name, email FROM users")
    .sqlite("DROP TABLE users")
    .sqlite("ALTER TABLE users_new RENAME TO users")
    .sqlite("CREATE UNIQUE INDEX users_email ON users(email)") // they go with the old table
    .mysql("ALTER TABLE users MODIFY email VARCHAR(100) NOT NULL")
    .postgres("ALTER TABLE users ALTER COLUMN email SET NOT NULL");
```

With foreign keys on, that `DROP` would also delete the rows that point to the table with
`ON DELETE CASCADE`. `run` turns them off meanwhile, and then checks that no row was left pointing to
nothing.

### What it does not do

- Compare your models with the tables, or write the SQL.
- `BEGIN` and `COMMIT` inside a migration, and what PostgreSQL does not allow in a transaction, such as
  `CREATE INDEX CONCURRENTLY`. Run that one apart, with `db.execute`.
- Triggers and procedures in MySQL, which it does not accept as prepared statements.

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

## Slow queries

`stent_log.blood` tells your program which statements were slow or failed. It goes around any
database, and what it is around does not change:

```blood
fn write(e: &Entry) {
    eprint_str(i64_to_string(e.micros / 1000));
    eprint_str(" ms: ");
    eprintln_str(e.sql);
}

fn sell(db: &mut dyn Database, sku: &String) -> Result<bool, DbError> {
    let mut log: Logged = stent_log.new(db, 200, write); // from 200 ms, and 0 is everything
    shop.sell_last(&mut log as &mut dyn Database, sku)
}
```

`write` is yours, so it goes wherever your program writes. An `Entry` has the SQL, how many
parameters it had, the time and the `DbError`, if any.

- **It never has the values of the parameters**, which can be passwords, tokens or one-time codes, nor
  the text of the error, where databases quote values. If you write SQL by hand with values in it,
  those are in the SQL.
- The time is what the program waited, with the network and the reading of the rows.
- `BEGIN`, `COMMIT` and `ROLLBACK` are there too. Nothing of a pool's own is.
- `write` must not keep the entry, nor use the database.

## Memory

Blood never frees memory by itself, so a process that runs for months would grow until it is killed.
The ORM frees everything that its operations use. What it gives to the program, the program frees:

| | Frees |
|---|---|
| `stent.free_rows(&mut products)` | The rows of a `find`, with their texts and binaries |
| `stent.free_table(&mut rows)` | The rows of a `db.query` |
| `q.clear()` | What the conditions of a query hold. It is then like `all()` |

```blood
fn show(db: &mut dyn Database, min: &f64) -> Result<i64, DbError> {
    let mut q: Query = all();
    q.filter(ge("price", min));
    let found: Result<Vec<Product>, DbError> = stent.find(db, &q);
    q.clear();
    match found {
        Result.Ok(rows) => {
            let mut products: Vec<Product> = rows;
            for p in &products { println_str(p.sku.as_str()); }
            stent.free_rows(&mut products);
            Result.Ok(1)
        }
        Result.Err(e) => Result.Err(e),
    }
}
```

A program that ends soon needs none of this. In one that does not:

- **Do not use what you freed**, nor free it twice, nor keep one of its texts: Blood compiles it, and
  the next query writes over it. To keep a text, copy it with `stent.text(name.as_str())`.
- **Do not add rows or characters to what a `find` returned** and then free it. Copy it first.
- **Your own variables also stay**, some bytes for each one in each call. `pool.run` and
  `transaction` free those of the function that they run. In a loop of your own, call `stent.enter()`
  before each request and `stent.leave()` after it, with the request in a function. Without them each
  request leaves some bytes, not whole rows.
- **Do not use `region { }` around the ORM**: with many of them, Blood takes valid references for
  old ones and stops the program.
- The memory of the largest result is kept for the next ones, and not given back to the system.

`contract.blood` runs 600 requests on each database, with rows, errors and transactions, and fails if
the memory grows.

## Time limits

Without them, a server that stops answering would block the program for ever. `set_timeouts`, before
`connect`, changes them:

```blood
let mut db: Postgres = stent_postgres.new();
db.set_timeouts(5, 600); // seconds to connect, and for each statement
```

They are 10 and 60 seconds if you do not call it, and 0 is no limit. What takes long, such as a report
or a change to a large table, needs its own connection or pool with a longer limit.

| | `DbError` | The connection | The statement |
|---|---|---|---|
| The server stops it at the limit | `Timeout` | Still works | Nothing was saved |
| No answer 5 seconds after the limit | `Connection` | Closed | **It may have been done or not** |

- PostgreSQL stops any statement at the limit, and MySQL only a `SELECT`. **An `UPDATE` in MySQL that takes
  longer is the second case**, and the server can still finish it. Check before you do it again, or
  make it something that can be done twice, like the one-time code above.
- If the connection is lost in the `COMMIT` of a transaction, it is not known either. Before that,
  nothing of the transaction is saved.
- A pool replaces the connections that were closed. `connect` opens again one that is not in a pool.
- Waiting for a lock counts. In MySQL that is `Conflict`, after the limit or 50 seconds, whichever is less.
- The limits replace the server's own `statement_timeout` and `max_execution_time`.
- With several addresses in the `host` of PostgreSQL, the limit to connect is for each one.

SQLite has no server. It waits 5 seconds for a lock and then returns `Conflict`.

## Errors

`Duplicate`, `Constraint`, `Conflict` (try again), `Connection`, `Timeout`, `Mismatch` (the column does not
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
framework, or fake the database in a test.

[`example/`](../example) shows it: `shop.blood` is the application, `main.blood` runs it on the
three databases, and `shop_test.blood` tests it with none.

An implementation of `query` must answer an `INSERT` for `insert_id` with one row that has the id. On
MySQL, which has no `RETURNING`, the driver does it.

To store your own type in a column, implement `Column` for it. If it has a `String` or a `Vec<u8>`,
make it in `load` with `stent.text` or `stent.copy_bytes`, and implement `release` for `free_rows`.

## Using it

Blood has no packages: copy `stent.blood`, `check_calls.sh`, the driver you need and, if you use them,
`stent_pool.blood`, `stent_migrate.blood`, `stent_retry.blood` and `stent_log.blood` next to your program, and link
the client library as [`prototype/Dockerfile`](../prototype/Dockerfile) does. Build with
`blood build --no-parallel`, and run `bash check_calls.sh main.blood` first: see below.

Copy all the files from the same version, and keep them as they are, so that you can replace them with the
next one. `stent.VERSION` says which one you have, and [`CHANGELOG.md`](../CHANGELOG.md) what changed.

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
- **Calling a method of a `&mut dyn Database` that is in a struct.** It compiles and does nothing. Put
  it in a variable first: `let db: &mut dyn Database = self.db;`.
- **Passing a function that is defined further down in the file**, to `transaction`, `pool.run` or
  `stent_log.new`. It compiles, and crashes when it is called: Blood passes it no arguments. Define it
  before the function that passes it.
- **Calling the methods of a generic type from another generic function.** The build fails in `llc`,
  so whatever uses a `Pool` names its driver.
- **Calling a generic function from another one**, if it does anything that depends on the type. It
  compiles, and crashes. So `find` and the others do that part themselves, and the rest is in functions
  that are not generic.
- **Passing a function that is defined further down in the file**, such as to `transaction` or to the
  `run` of a pool. It compiles, and crashes when it is called. Define it before the function that
  passes it.
- **Returning a reference to a variable of the function.** Blood allows it, but never frees that memory,
  and later takes others at the same address for old ones.
- **Freeing a list or text that was read with `as_str`, `get`, `first` or `last`.** Blood remembers the
  address for ever, and a later variable there stops the program with `stale reference`. So the ORM
  keeps that memory and uses it again.
- **Naming a function like one of Blood's**, such as `alloc`. Another module that imports it gets
  Blood's, without a warning.
- **Some functions and constants in generic functions** (`E0801`). The compiler mixes up two lists of
  names, and a type parameter such as `T` can hide any function or constant, depending on the names
  that come before it in the file. Declaring the type parameters at the top of the file avoids it, as
  `enum TypeNames` does in `stent.blood`. Do the same if your own generic functions fail to build.
- **Two calls to generic functions at the same place of two files**, counting bytes from the start of each
  one. The compiler mixes them up: a `col` of one of your models can read a text as a number, without a
  warning. `bash check_calls.sh main.blood` finds them in all the files of a program, and a line of comment
  before one of the two fixes it. Run it before each build, as `test.sh` does.
- **Type errors in an imported module's functions** are only warnings. `test.sh` turns them into
  failures; do the same in your build.
