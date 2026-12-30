# Cómo se trabaja en este repo

`main` está protegida: todo cambio entra por un pull request, sin push directo.

1. Crea una rama desde `main` actualizada, con un nombre corto que diga qué cambia (`sqlite-prototype`).

   ```
   git switch main && git pull && git switch -c mi-cambio
   ```

2. Sube la rama y abre el PR como borrador. Un PR, un solo tema.

   ```
   git push -u origin mi-cambio && gh pr create --draft
   ```

   El título y la descripción quedan como mensaje del commit en `main`: cuenta qué cambia y cómo comprobarlo.

3. Cuando esté listo y la comprobación `test` pase, márcalo como listo y fusiónalo.

   ```
   gh pr ready && gh pr merge --squash
   ```

Cada PR queda como un solo commit en `main` y GitHub borra su rama al fusionar.
No se exige aprobación, porque GitHub no deja aprobar un PR propio. Si se suma otra persona, conviene exigir una.
