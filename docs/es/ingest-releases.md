# Ingesta de releases de paquetes

Los paquetes externos de `[x]` se publican desde sus propios repositorios.
Los tags se crean automáticamente cuando `main` lleva una versión nueva.

## Flujo

1. Mergea un cambio de versión en `main` de `equislinux/xpm`,
   `equislinux/xpm-aur` o `equislinux/xgen`. El workflow `Tag release` crea
   `vX.Y.Z` y dispara el workflow de release del paquete.
2. Ejecuta **Ingest latest releases** manualmente desde Actions sobre `main`.
3. Para cada entrada de `packages.toml`, el workflow consulta el último release
   de GitHub, lo compara con la versión ya publicada en `[x]` y sólo actualiza
   los paquetes con una versión superior. Los que ya están al día o tienen una
   versión más nueva se dejan intactos.
4. Los paquetes actualizados se firman, se eliminan los ficheros antiguos de
   esos paquetes y se reconstruyen ambas bases de datos.
5. El workflow pushea una rama `ingest/latest-*` y escribe la URL de comparación
   en el resumen del run. Abre el PR y mergealo; el deploy de Pages es
   automático.

El disparo manual permite publicar uno, dos o los tres paquetes cuando estén
listos. Si lo ejecutas otra vez más tarde, sólo procesa lo que siga siendo más
nuevo.

## Firma

El workflow espera estos secretos del repositorio:

- `X_REPO_GPG_PRIVATE_KEY_B64` — clave privada armored codificada en base64;
- `X_REPO_GPG_PASSPHRASE` — passphrase de la clave, si tiene;
- `X_REPO_GPG_KEY_FPR` — fingerprint usada como signing key id.

Sin los secretos el workflow falla; por defecto nunca publica un repositorio sin
firmar.

## Retención

`[x]` conserva sólo la última versión de cada paquete gestionado por
`packages.toml`. Las versiones históricas siguen disponibles como assets de
GitHub Releases. `x-scripts` y los paquetes propios de la distro mantienen su
flujo actual de build/import.
