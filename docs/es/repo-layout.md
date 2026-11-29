# Estructura del repositorio

## Nivel superior

```
app/                  Página Next.js (layout, page y estilos)
packages/             Fuentes de paquetes y artefactos de build
public/               Contenido estático servido en GitHub Pages
  repo/x86_64/        Repositorio [x] de pacman (db + tarballs .pkg.tar.zst)
  x/x86_64/           Endpoint nativo (.xp) usado por xpm
  images/, fonts/     Assets de la web
build-packages.sh     Script local de build + repo-add
docs/                 Documentación
.github/workflows/    Workflows de CI/CD
```

## packages/

Un directorio por paquete. Cada uno puede contener un `PKGBUILD`, un `XBUILD`, o
ambos, además de los archivos propios del paquete.

- `PKGBUILD` — descriptor de fuente compatible con Arch. Se construye con `makepkg` y
  produce un `.pkg.tar.zst` para el repositorio de **pacman**.
- `XBUILD` — descriptor nativo para la vía **xpkg/xpm**, produce un paquete `.xp`.
  Lo construye y publica `scripts/build-xp.sh` (ver `docs/build-x-native-workflow.md`).

El README señala que mientras `PKGBUILD` se mantiene para el tooling legacy de Arch,
`XBUILD` es la vía nativa para `xpkg`/`xpm`.

### Paquetes construibles (PKGBUILD)

- **`x-release`** — identidad y branding de X Linux (PKGBUILD `1.0-9`). Incluye la
  plantilla `os-release`, defaults de GRUB, logo de distribución y la
  herramienta `x-release-apply`, además de hooks de pacman (`99-x-os-release.hook`,
  `99-x-grub.hook`) que reaplican el branding tras actualizaciones de
  `filesystem`/`grub`. Lo de GRUB es opcional (guarda `/boot/grub`), así que el
  paquete es seguro en sistemas headless como WSL; los fondos viven en
  `x-wallpapers` (optdepends).
- **`x-wallpapers`** — fondos de escritorio (PKGBUILD `1.0-1`). Instala
  `/usr/share/backgrounds/x/x-wallpaper.{png,jpg}`. Va aparte para que las
  instalaciones headless no carguen las imágenes.
- **`x-dev`** — paquete de entorno de desarrollo (PKGBUILD `1.0-2`). Instala
  `/usr/bin/x-dev-env` y helpers bajo `/usr/share/x-dev/` (aliases de shell, scripts
  de setup de NVIDIA/QEMU/Node). Depende de `zsh git base-devel curl wget`.
  `install=x-dev.install` ejecuta la lógica post-instalación.
- **`opencode-bin`** — binario oficial precompilado del CLI opencode
  (`anomalyco/opencode`, `1.18.34`), redistribuido para que `agents=yes` y los
  usuarios de `x agent` tengan agente sin recurrir a AUR.
  `provides`/`conflicts` `opencode`; el tarball va verificado por checksum en el
  PKGBUILD.

Los artefactos del repo pacman `[x]` se construyen con `build-packages.sh`
(`makepkg` + `repo-add`); el endpoint nativo `.xp` se construye con
`scripts/build-xp.sh` (`xpkg`). Las recetas usan `PKGBUILD` (compatible Arch) o
`XBUILD` (nativo).

### x-scripts: artefacto importado, sin fuente aquí

`x-scripts` **no** se construye en este repositorio. Su `PKGBUILD` vive en el repo
hermano `equislinux/scripts` bajo `scripts/packaging/` y empaqueta todo el payload de
aprovisionamiento (fases, CLI `x`, configs). El tarball resultante se construye allí y
se **importa** a este repo, commiteado bajo `public/repo/x86_64/` (actualmente
`x-scripts-0.1.0-53-any.pkg.tar.zst`).

- No existe un directorio de fuente `packages/x-scripts/` aquí.
- El artefacto publicado y el `PKGBUILD` de `scripts/packaging/` están alineados en
  `0.1.0-53` (el payload de aprovisionamiento actual). `build-packages.sh` importa el
  build hermano automáticamente; vuelve a ejecutarlo al republicar el payload.

### Solo recetas

`packages/*/` guarda recetas de build (`PKGBUILD`, `XBUILD` y auxiliares); los
binarios viven solo en los repositorios generados (`public/repo/x86_64` para pacman,
`public/x/x86_64` para xpm).

## public/repo/x86_64/ — el repositorio [x] de pacman

Este directorio es el repositorio orientado a pacman. Archivos presentes:

| Archivo | Rol |
|---|---|
| `x.db`, `x.db.tar.gz` | Base de datos de paquetes (`x.db` es la copia sin comprimir de `x.db.tar.gz`). |
| `x.files`, `x.files.tar.gz` | Base de datos de listas de archivos para `pacman -F`. |
| `*.pkg.tar.zst` | Los paquetes: `xpm-0.1.1-1` (se conserva el `xpm-0.1.0-38` anterior), `xpm-aur-0.1.4-7`, `x-release-1.0-9`, `x-wallpapers-1.0-2`, `x-kde-settings-1.0-2`, `x-dev-1.0-2`, `x-scripts-0.1.0-53`, `opencode-bin-1.18.34-1`. |
| `SHA256SUMS` | Checksums de todos los archivos del directorio. |
| `signing.pub`, `trustedkeys.gpg` | Material de firma/confianza consumido por el endpoint nativo. |

Los clientes configuran el repositorio en `pacman.conf` como:

```
[x]
Server = https://equislinux.github.io/x-repo/repo/x86_64
```

### Cómo se actualiza la base de datos (repo-add)

La base de datos nunca se edita a mano. `build-packages.sh` la regenera con
`repo-add`:

```bash
cd public/repo/x86_64
rm -f x.db x.files x.db.tar.gz x.files.tar.gz x.db.tar.gz.old x.files.tar.gz.old
repo-add -R x.db.tar.gz *.pkg.tar.zst
rm -f x.db x.files
cp x.db.tar.gz x.db
cp x.files.tar.gz x.files
rm -f SHA256SUMS SHA256SUMS.sig
sha256sum $(find . -maxdepth 1 -type f ! -name 'SHA256SUMS*' -printf '%P\n' | sort) > SHA256SUMS
```

- `repo-add` crea `x.db.tar.gz` y `x.files.tar.gz` a partir de los `.pkg.tar.zst`.
- La base se reconstruye desde cero a partir de los tarballs presentes en el
  directorio, así que también se eliminan entradas de paquetes que ya no existen.
- `x.db`/`x.files` son copias planas de los `.tar.gz` para que pacman pueda leerlos
  directamente.
- Con `X_REPO_SIGN_KEY` definida, `repo-add -s` firma la base y todos los artefactos
  (ver `signing.md`); sin clave, el repo se publica sin firmar y se avisa por stderr.
- `SHA256SUMS` se regenera a partir de todos los archivos del directorio.

## public/x/x86_64/ — endpoint nativo .xp

Endpoint complementario para `xpm`. Contiene paquetes `.xp` (`xpm`, `xpkg`,
`x-release`, `x-dev`, `opencode-bin`, `x-scripts`, `xpm-aur`), su
propia base de datos (`x.db.tar.gz`, `x.files.tar.gz` + copias `x.db`/`x.files`),
firmas por archivo, `history.json`, `signing.pub`/`trustedkeys.gpg` y un
`SHA256SUMS`. Se regenera con `scripts/build-xp.sh` y se despliega con el mismo
workflow de Pages. Se sirve en `https://equislinux.github.io/x-repo/x/x86_64/`. La URL de
repositorio documentada para `xpm` es `https://equislinux.github.io/x-repo/x/$arch`.

## build-packages.sh

Script local (se ejecuta desde la raíz del repo; requiere un entorno tipo Arch con
`makepkg` y `repo-add`). El script:

1. Construye en su sitio los paquetes PKGBUILD configurados
   (`build_pkgbuild x-release`, `build_pkgbuild x-dev`) con `makepkg -cf --noconfirm`.
   El helper `build_xbuild` para la vía nativa existe pero está comentado.
2. Importa `../scripts/packaging/x-scripts-*.pkg.tar.zst` cuando existe, copia los
   tarballs recién construidos de `x-release`/`x-dev` a `public/repo/x86_64/` y
   elimina después esos artefactos de build (los binarios commiteados bajo los demás
   directorios `packages/*` no se tocan).
3. Regenera la base de datos de pacman y `SHA256SUMS` como se muestra arriba.
4. Imprime el recordatorio final:

```
Commit public/repo/x86_64/ and push, then run the deploy workflow.
```

Para añadir un paquete PKGBUILD nuevo al flujo, añade su directorio a las llamadas
`build_pkgbuild`. Los paquetes construidos externamente (como `x-scripts`) se importan
automáticamente desde `../scripts/packaging/`; también puedes dejar un `.pkg.tar.zst`
directamente en `public/repo/x86_64/` antes de ejecutar
`./build-packages.sh --index-only`.
