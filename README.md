# stent-orm

[![CI](https://github.com/julianjjo/stent-orm/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/julianjjo/stent-orm/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/julianjjo/stent-orm)](https://github.com/julianjjo/stent-orm/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

**An ORM for the [Blood](https://github.com/jkindrix/blood) programming language.** Define your own
models, and use them on SQLite, MySQL and PostgreSQL with the same code.

Several unrelated languages are called Blood. This project is for `jkindrix/blood`, a research
systems language with algebraic effects and generational memory safety.

> **Early work.** The first version is [0.1.0](https://github.com/julianjjo/stent-orm/releases/tag/v0.1.0).
> Until 1.0, a new minor version can change the API; the [changelog](CHANGELOG.md) says what to change in
> a program. See the [limitations](#limitations) before you depend on it.

## Quick start

You need Git and Docker. Blood's compiler only runs on Linux x86-64, so everything here runs
in containers. Blood has no packages: you copy the ORM's files next to your program.

**1. Get version 0.1.0**, and copy the ORM, the driver of your database and `check_calls.sh`:

```
git clone --branch v0.1.0 https://github.com/julianjjo/stent-orm.git
cd stent-orm
mkdir my-app
cp stent/stent.blood my-app
cp stent/stent_sqlite.blood my-app
cp stent/check_calls.sh my-app
```

**2. Save this as `my-app/hello.blood`:**

```blood
mod stent;
mod stent_sqlite;
use stent.{Database, DbError, Model, Fields, Query, Value, col, opt, text, all, ge};
use stent_sqlite.{Sqlite};

pub struct User { pub id: i64, pub name: String, pub score: f64, pub email: Option<String> }

// A model is a struct and one line for each of its columns.
impl Model for User {
    fn table(&self) -> &str { "users" }
    fn map(&self, f: &mut Fields) -> User {
        User {
            id: col(f, "id", &self.id),
            name: col(f, "name", &self.name),
            score: col(f, "score", &self.score),
            email: opt(f, "email", &self.email), // can be NULL
        }
    }
}

fn run(db: &mut dyn Database) -> Result<i64, DbError> {
    let none: Vec<Value> = Vec.new();
    match db.execute("CREATE TABLE users(id INTEGER PRIMARY KEY, name TEXT NOT NULL, score REAL NOT NULL, email TEXT)", &none) {
        Result.Ok(_) => {}
        Result.Err(e) => { return Result.Err(e); }
    }
    let ana: User = User { id: 1, name: text("Ana"), score: 9.5, email: Option.None };
    match stent.insert(db, &ana) {
        Result.Ok(_) => {}
        Result.Err(e) => { return Result.Err(e); }
    }
    let mut q: Query = all();
    q.filter(ge("score", &5.0)).order_by("name").limit(10);
    let found: Result<Vec<User>, DbError> = stent.find(db, &q);
    q.clear();
    match found {
        Result.Ok(users) => {
            for u in &users { println_str(u.name.as_str()); }
            Result.Ok(users.len() as i64)
        }
        Result.Err(e) => Result.Err(e),
    }
}

fn main() -> i32 {
    let mut db: Sqlite = stent_sqlite.new();
    let opened: Result<i64, DbError> = db.open(":memory:");
    let done: Result<i64, DbError> = match opened {
        Result.Ok(_) => run(&mut db as &mut dyn Database),
        Result.Err(e) => Result.Err(e),
    };
    let code: i32 = match done {
        Result.Ok(_) => 0,
        Result.Err(_) => { println_str(db.message().as_str()); 1 }
    };
    db.close();
    code
}
```

Errors are matched by hand because `?` does not propagate them in this version of the compiler.

**3. Build it and run it.** The image has the compiler and the clients of the three databases:

```
docker build -t stent-blood prototype
docker run --rm -v "${PWD}/my-app:/my-app" -w /my-app stent-blood bash -c "bash check_calls.sh hello.blood && /opt/blood/blood build --no-parallel hello.blood && ./build/debug/hello"
```

The last line that it prints is `Ana`. The compiler also prints many lines about debug info, which do no harm.

> **Run `check_calls.sh` before each build, and build with `--no-parallel`.** The compiler can mix up two
> calls without a warning, and a program then reads a text as a number. `check_calls.sh` finds them.

## What it does

| | |
|---|---|
| **Models** | Any struct, also with only part of the columns of a table |
| **Columns** | Integers, floating point, booleans, text, binary, dates, exact decimals, UUID and JSON, all of them optional (`NULL`) if you want |
| **Queries** | Find, insert, update and delete, with AND, `OR` and `IN`, order and limit, counting, generated ids and many rows in one insert. Values never become part of the SQL text |
| **[Relations](stent/README.md#relations)** | Rows of other tables inside a model, such as a user with their orders, without a query for each one |
| **[Transactions](stent/README.md#transactions)** | They can start again after a deadlock, if you ask for it |
| **[Migrations](stent/README.md#migrations)** | Changes to the tables, applied once and in order |
| **[Connection pool](stent/README.md#connection-pool)** | One for each process, on MySQL and PostgreSQL |
| **[TLS](stent/README.md#encrypted-connections)** | You can require it, with the server's identity checked |
| **[Time limits](stent/README.md#time-limits)** | To connect and for each statement, on MySQL and PostgreSQL |
| **[Errors](stent/README.md#errors)** | The same ones on the three databases |
| **[Log of slow queries](stent/README.md#slow-queries)** | Optional, and without their values |
| **[Memory](stent/README.md#memory)** | Does not grow with each query, for processes that run for months |

## Documentation

- [How to use the ORM](stent/README.md): models, column types, queries and everything above.
- [How to connect it to a framework](stent/FRAMEWORKS.md), with a whole example. We know of no web framework
  for this Blood, so there is no ready-made integration.
- [Changelog](CHANGELOG.md): what is in each version. `stent.VERSION` says which one your files are.
- [`example/`](example): a shop on the three databases, migrations, relations, a pool, one-time codes and a
  small web server.

## How it works

Your code receives a `&mut dyn Database` and never names a database, so the same function runs on the three.
The `map` of a model says which columns it has, and the same lines write a row and read it back. Each driver
turns that into the SQL of its database, and calls its C client library (`libsqlite3`, `libmysqlclient` or
`libpq`) directly through Blood's foreign function interface, with no C code in between.

| File in [`stent/`](stent) | Purpose |
|---|---|
| `stent.blood` | Models, column types, queries, relations and transactions |
| `stent_sqlite.blood`, `stent_mysql.blood`, `stent_postgres.blood` | The drivers. Copy the ones that you use |
| `stent_pool.blood` | Connection pool |
| `stent_migrate.blood` | Migrations |
| `stent_retry.blood` | Transactions that start again after a conflict |
| `stent_log.blood` | Log of slow and failed queries |
| `check_calls.sh` | Finds the calls that the compiler would mix up |

[`prototype/`](prototype) is the experiment that the ORM was built on, and its `Dockerfile` is still the one
that has the compiler. Its [notes](prototype/README.md) cover the compiler bugs found along the way.

## Tests

They need Docker with Compose. They run the ORM and the examples against throwaway servers, and the last
command removes them:

```
docker compose -f stent/compose.yml run --build --rm test
docker compose -f stent/compose.yml down -v
```

## Limitations

- **Blood is a pre-release research compiler**, so think twice before using this in production. Some
  mistakes compile and only fail when the program runs:
  [what Blood does not allow](stent/README.md#what-blood-does-not-allow) lists the ones we found.
- **Linux x86-64 only**, because of the compiler. On Windows, use Docker or WSL.
- **You copy the files and configure the linking.** Blood has no packages, and cannot declare which C
  libraries a program needs. The [`Dockerfile`](prototype/Dockerfile) shows how to link them.
- **Nothing of the ORM can be shared between threads.** Use several processes.

## Contributing

Issues and pull requests are welcome. `main` is protected, so every change goes through a pull
request, in English. [CONTRIBUTING.md](CONTRIBUTING.md) has the steps.

## License

[MIT](LICENSE)
