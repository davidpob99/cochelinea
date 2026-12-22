# Guía de contribución

## 1. Estructura de ramas

Tenemos dos ramas principales, ambas protegidas:

* **`main` (Producción):** Solo contiene código estable y listo para producción. Cada merge en esta rama representa una nueva versión oficial (p. ej., v1.0.0, v1.1.0). Nunca hacemos push directamente aquí.
* **`develop` (Integración/Staging):** Es la rama principal de trabajo colaborativo. Aquí integramos todas las nuevas funcionalidades y correcciones antes de llevarlas a producción. No se permiten pushes directos; todo debe pasar por una Pull Request (PR).

## 2. Convención de nombres de ramas

Todas las ramas nuevas deben crearse a partir de `develop` (excepto los hotfixes). Para mantener la trazabilidad, usamos siempre minúsculas, guiones y el número de la Issue correspondiente.

**Formato obligatorio:** `tipo/numero_issue-descripcion`

* **`feature/...`**: Para nuevas funcionalidades. (p. ej., `feature/12-integracion-stripe`)
* **`bugfix/...`**: Para corregir errores encontrados durante el desarrollo. (p. ej., `bugfix/45-boton-login-roto`)
* **`hotfix/...`**: **Excepción:** Se crea directamente desde `main` para corregir un error crítico que está en producción. (p. ej., `hotfix/99-caida-servidor`)

## 3. Gestión de Issues

Antes de escribir código, asegúrate de que existe una Issue, creada con una de las [plantillas](.github/ISSUE_TEMPLATE/) disponibles. Las clasificamos así:

* **Tipo:** La issue debe indicar claramente si es un Bug, una Feature o una Task.

## 4. Flujo de trabajo paso a paso

1. **Actualiza tu entorno local:**
   ```bash
   git checkout develop
   git pull origin develop
   ```
2. **Crea tu rama:**
   ```bash
   git checkout -b feature/12-mi-nueva-tarea
   ```
3. **Programa y haz commit:** Escribe mensajes de commit claros y descriptivos.
4. **Sube tu rama:**
   ```bash
   git push -u origin feature/12-mi-nueva-tarea
   ```
5. **Abre una Pull Request:** Ve a GitHub y abre una PR apuntando a `develop`.

> Consejo: En la descripción de la PR debes escribir `Closes #12` (cambiando el número por el de tu issue). Así GitHub cerrará la issue automáticamente cuando se apruebe y se haga merge del código.

## 5. Reglas de las Pull Requests (revisión de código)

Para que una PR se pueda mergear en `develop`, debe cumplir estos criterios:

- **Aprobación:** Requiere al menos 1 revisión y aprobación de otro desarrollador.
- **Checks:** Si hay tests automáticos, deben pasar.
- **Limpieza:** Una vez mergeada tu PR, borra tu rama en GitHub para mantener el repositorio limpio.

## 6. Versiones de producción

Cuando consideremos que `develop` es estable y tiene las funcionalidades necesarias para una nueva versión:

1. Actualiza el campo `version` de `pubspec.yaml` en `develop`.
2. Abre una PR de `develop` a `main`.
3. El equipo la revisa y la aprueba.
4. Al hacer merge en `main`, el workflow [Release](.github/workflows/release.yml) de GitHub Actions crea el tag (p. ej., `v1.1.0`) y la Release correspondiente. Si el tag ya existe, el workflow falla.
