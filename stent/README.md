# stent-orm

Define your own models, and use them on SQLite, MySQL and PostgreSQL with the same code.

It is early: there is no connection pool, migrations or relations yet, and a column
can only be `i32`, `i64`, `f64` or `String`, or an `Option` of those.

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
unused.filter(eq("id", &login.code_id)).filter(eq("used", &0));
match stent.update(db, &use_it, &unused) {
    Result.Ok(rows) => { if rows != 1 { return Result.Ok(false); } }
```

Reading the code first and marking it afterwards is not safe, not even in a transaction.
`otp_race.sh` checks this with eight processes on each database.

## Errors

`Duplicate`, `Constraint`, `Conflict` (try again), `Connection`, `Mismatch` (the column does not
hold what the model says), `BadQuery` and `Other` mean the same on every database. `db.message()`
has the text.

## Frameworks, pools and tests

Application code receives `db: &mut dyn Database` and never names a database. `Database` is a trait
with five methods: `dialect`, `execute`, `query`, `transaction` and `message`. Implement it to plug the ORM into a
framework, add a pool or logging, or fake the database in a test.

[`example/`](../example) shows it: `shop.blood` is the application, `main.blood` runs it on the
three databases, and `shop_test.blood` tests it with none.

To store your own type in a column, implement `Column` for it.

## Using it

Blood has no packages: copy `stent.blood` and the driver you need next to your program, and link
the client library as [`prototype/Dockerfile`](../prototype/Dockerfile) does.

## Tests

```
docker compose -f stent/compose.yml run --build --rm test
docker compose -f stent/compose.yml down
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
- **Type errors in an imported module's functions** are only warnings. `test.sh` turns them into
  failures; do the same in your build.
