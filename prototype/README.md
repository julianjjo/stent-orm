# Prototipo: Blood hablando con SQLite

`sqlite.blood` abre una base, crea una tabla, inserta con parámetros y consulta.
Llama a `libsqlite3` directamente por la FFI de Blood, sin shim en C.

```
docker build -t stent-proto prototype
docker run --rm stent-proto
```

`check.sh` compara la salida del programa y vuelve a leer el archivo con el CLI de `sqlite3`.
Probado con Blood `3ceccbd` (2026-12-12), Linux x86-64, SQLite 3.45.1.

## Bugs de Blood encontrados

No figuran en su `KNOWN_LIMITATIONS.md`. Los tres compilan sin avisar.

**1. `?` no propaga errores.** El programa sigue como si nada. En `mir_lower_expr.blood`,
`lower_try_expr` está marcado como "simplified" y solo evalúa la expresión.

```blood
fn fail() -> Result<i32, i32> { Result.Err(42) }
fn b() -> Result<i32, i32> { fail()?; println_str("sigue"); Result.Ok(0) }  // imprime "sigue"
```

**2. `Err` se lee con el tipo de `Ok`.** Si `Ok` es más pequeño, el error se trunca.
`Result<i32, String>` devuelve un texto vacío y `Result<i32, i64>` pierde los 32 bits altos.
`Result<String, String>` y `Result<T, i32>` funcionaron en las pruebas.

**3. Un literal convertido a puntero se corta a 32 bits.** `0xFFFFFFFFFFFFFFFF as *const u8`
da `0xFFFFFFFF`. Pasar por una variable `i64` lo evita.

## Lo que condiciona el diseño del ORM

| Límite | Consecuencia |
|---|---|
| Bugs 1 y 2 | Errores como código `i32`, con `match` explícito. El texto se pide a la conexión. |
| Con `T: Trait`, `T.from_row()` no compila | El modelo se pasa como valor (`&T`) o como función `fn(...) -> T`. Ambas funcionaron. |
| Un efecto no puede devolver más de 8 bytes (E0806) | Las filas no pueden volver por `perform`; hace falta un parámetro `&mut`. |
| `linear` detecta una conexión sin cerrar, pero no si se sale antes con `return` | Ayuda, pero no garantiza el cierre. |
| No se puede declarar qué biblioteca enlazar | Quien use el ORM tiene que configurar el enlace (ver `Dockerfile`). |
| `String` no se construye desde bytes | Copiar texto de SQLite exige escribir sobre su buffer (`copy_str`). |
| El compilador publicado es solo Linux x86-64 | En Windows hace falta Docker o WSL. |

Funcionaron también los genéricos (`Repo<T>`), los métodos encadenados con `&mut self` y un
módulo importado que contiene el `bridge`.
