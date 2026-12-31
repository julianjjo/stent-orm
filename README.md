# stent-orm

[![CI](https://github.com/julianjjo/stent-orm/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/julianjjo/stent-orm/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

**An ORM in the making for the [Blood](https://github.com/jkindrix/blood) programming language.**

Several unrelated languages are called Blood. This project is for `jkindrix/blood`, a research
systems language with algebraic effects and generational memory safety.

> **Early work.** The ORM in [`stent/`](stent) can insert, find, update and delete your own models
> on the three databases, and its API can still change. [`prototype/`](prototype) is the experiment
> it was built on.

## Status

| | State |
|---|---|
| Create a table, insert and query from Blood, on SQLite, MySQL and PostgreSQL | Works, in the prototype |
| Bound parameters, so values never become part of the SQL text | Works, in the prototype |
| 64-bit integers, floats, UTF-8 text and optional (`NULL`) columns | Works, in the prototype |
| Defining your own models and DTOs | Works, in the ORM |
| One API and the same errors for the three databases | Works, in the ORM |
| `OR` and `IN` filters, counting, generated ids and inserting many rows at once | Works, in the ORM |
| Required TLS, with the server's identity checked | Works, in the ORM |
| Transactions, and rows affected by each change | Works, in the ORM |
| Transactions that start again after a deadlock, if you ask for it | Works, in the ORM |
| Connection pool for each process, on MySQL and PostgreSQL | Works, in the ORM |
| Time limits to connect and for each statement, on MySQL and PostgreSQL | Works, in the ORM |
| Optional log of slow queries, without their values | Works, in the ORM |
| Guide and example to connect it to a web framework | [Written](stent/FRAMEWORKS.md) |
| Memory that does not grow with each query, for processes that run for months | Works, in the ORM |
| Dates, exact decimals, booleans, binary, UUID and JSON columns | Works, in the ORM |
| Migrations: changes to the tables, applied once and in order | Works, in the ORM |
| Relations, such as a user with their orders, without a query for each one | Works, in the ORM |
| A package you can import | Not possible yet: Blood has no packages, so you copy the files |

## The ORM

```blood
pub fn names_with_score(db: &mut dyn Database, min: f64) -> Result<Vec<UserName>, DbError> {
    let mut q: Query = all();
    q.filter(ge("score", &min)).order_by("name").limit(10);
    let names: Result<Vec<UserName>, DbError> = stent.find(db, &q);
    q.clear();
    names
}
```

`UserName` is a struct of the application, and the same function runs on the three databases. See
[how to define models and use them](stent/README.md) and the [example](example).

## Try the prototype

You need Git and Docker with Compose. Blood's compiler binary only runs on Linux x86-64, so
everything runs in containers, and the first build downloads the compiler and the database
clients.

```
git clone https://github.com/julianjjo/stent-orm.git
cd stent-orm
```

**SQLite**

```
docker build -t stent-proto prototype
docker run --rm stent-proto
```

It prints the rows it read back, then two errors caused on purpose:

```
2
1 | Ana Muñoz 🩸 | 9.5 | ana@example.com
9007199254740993 | x'); DROP TABLE users;-- | 7.25 | NULL
expected error 19: UNIQUE constraint failed: users.id
expected error 1: near "SELEC": syntax error
PASS
```

`PASS` means that the output was the expected one and that the database's own command-line client
read the same data.

**MySQL and PostgreSQL**

These start throwaway servers, and the last command removes them:

```
docker compose -f prototype/compose.yml run --build --rm check
docker compose -f prototype/compose.yml run --build --rm check-postgres
docker compose -f prototype/compose.yml down
```

## What the prototype's code looks like

From [`prototype/sqlite.blood`](prototype/sqlite.blood), where `insert` and `select_min_score` are
written by hand for `User`. The ORM does that part for you:

```blood
let u1: User = User { id: 1, name: text("Ana Muñoz 🩸"), score: 9.5, email: Option.Some(text("ana@example.com")) };
match insert(db, &u1) { Result.Ok(_) => {} Result.Err(e) => { return Result.Err(e); } }
```

```blood
let users: Vec<User> = match select_min_score(db, 5.0) {
    Result.Ok(v) => v,
    Result.Err(e) => { return Result.Err(e); }
};
print_users(&users);
```

Errors are matched by hand because `?` does not propagate them in the compiler version used here.

## How it works

Each program calls the database's C client library (`libsqlite3`, `libmysqlclient` or `libpq`)
directly through Blood's foreign function interface, with no C code in between.

| File in [`prototype/`](prototype) | Purpose |
|---|---|
| `sqlite.blood`, `mysql.blood`, `postgres.blood` | The same demo for each database |
| `common.blood` | The `User` model and shared helpers |
| `check.sh`, `check_mysql.sh`, `check_postgres.sh` | Build and run a demo, then verify its result |
| `Dockerfile`, `compose.yml` | The compiler at a pinned commit, and the database servers |

The [prototype notes](prototype/README.md) cover the tested versions, how the three databases
differ, the compiler bugs found along the way and what they mean for the ORM's design.

## Limitations

- **Not for production.** This is a prototype, and Blood itself is a pre-release research compiler.
- **Linux x86-64 only**, because of the compiler. On Windows, use Docker or WSL.
- **You configure the linking.** Blood cannot declare which C libraries a program needs. The
  [`Dockerfile`](prototype/Dockerfile) shows how the prototype does it.

## Contributing

Issues and pull requests are welcome. `main` is protected, so every change goes through a pull
request, in English. [CONTRIBUTING.md](CONTRIBUTING.md) has the steps.

## License

[MIT](LICENSE)
