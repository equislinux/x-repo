# Ingesta de releases de paquetes

Los paquetes externos de `[x]` se publican desde sus propios repositorios y se
ingieren desde los assets de GitHub Releases. Las versiones aprobadas viven en
`packages.lock.toml`.

## Flujo

1. Publica el release en el repositorio del paquete (por ejemplo
   `equislinux/xpm`), generando el `.pkg.tar.zst`, el `.xp` y `SHA256SUMS`.
2. Actualiza `packages.lock.toml` en un PR a `main` con el tag y los nombres
   exactos de los assets.
3. Ejecuta **Ingest locked releases** manualmente desde Actions en `main`,
   indicando la rama del lock. El workflow siempre ejecuta el script confiable
   de `main`. Descarga los assets fijados, verifica sus `SHA256SUMS`, los firma
   con la clave del proyecto, elimina versiones anteriores de los mismos
   paquetes y reconstruye ambas bases de datos.
4. El workflow commitea los artefactos generados en la rama del lock. Revisa el
   cambio del lock y los artefactos juntos, y mergea.
5. El workflow `Deploy Website to GitHub Pages` se ejecuta automáticamente para
   cambios bajo `public/`.

## Firma

El workflow espera estos secretos del repositorio:

- `X_REPO_GPG_PRIVATE_KEY_B64` — clave privada blindada en base64;
- `X_REPO_GPG_PASSPHRASE` — passphrase de la clave, si tiene;
- `X_REPO_GPG_KEY_FPR` — fingerprint usada como signing key id.

Sin los secretos el workflow falla; por defecto nunca publica un repositorio sin
firmar.

## Retención

`[x]` conserva sólo las versiones indicadas en el lock para los paquetes
gestionados. Las versiones históricas siguen disponibles como assets de GitHub
Releases. `x-scripts` y los paquetes propios de la distro mantienen su flujo
actual de build/import.
