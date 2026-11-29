# Changelog

All notable changes to the x-repo project will be documented in this file.

## [Unreleased]

### Changed
- **xpm 0.1.1-1**: parallel downloads, signature verification and metadata
  parsing for upgrades; a validated package cache and cached signatures are
  reused; repository sync is conditional (ETag/304 with local SHA validation)
  and fetches `.db`/`.files` concurrently. Package metadata records are staged
  before upgrades replace files, and failed signatures are reported before
  metadata is parsed. Older `xpm-0.1.0-38` artifacts are kept in the
  repository directory.
- **xpm 0.1.0-38**: fix `xpm bootstrap` for clean chroots: sync and verify
  with the host keyring and copy its public material (including
  `trustedkeys.gpg`) into the target. This repairs `xpm-aur` chroot template
  creation when `/etc/xpm.conf` uses `gpg_dir = "/etc/pacman.d/gnupg"`.
- **xpm 0.1.0-37**: xpm now owns its local database exclusively and never
  writes pacman's database. File conflicts are resolved across the whole
  transaction (files can move between packages, e.g. `openssl` ->
  `openssl-3`), upgrade cleanup keeps files claimed by other targets,
  `xpm check --repair` rebuilds corrupted manifests from `.MTREE`, and ALPM
  hooks query xpm through a temporary `pacman` shim so `mkinitcpio` keeps
  working without a synced pacman database.
- **Repository cleanup (2026-11-09)**: retired the `xfetch-bin` and `xtop-git`
  packages from `[x]` and the native `.xp` endpoint; X installs
  `xfetch-core-bin`/`xtop-bin` from the AUR through `xpm-aur`. Removed debug
  split packages, stale `*.pkg.tar.zst`/`*.xp` builds and `*.old.sig` files.
- **xpm 0.1.0-27**: resolver now prefers an exact package name over `provides`,
  supports `repo/name`, reports substitutions and checks installed/target
  conflicts; dead code and unused dependencies removed.
- **xpm-aur 0.1.3-9**: unused dependencies and dead code removed; rebuilt
  against xpm 27.
- **x-scripts 0.1.0-48**: generation reasons follow the invoking package
  manager (`xpm`/`xpm-pre` or `pacman`/`pacman-pre`); installer network phase
  is English.
- **x-wallpapers 1.0-2** and **x-kde-settings 1.0-2**: new default wallpaper
  (optimized PNG/JPEG) aligned with the current desktop.

### Added
- **x-wallpapers 1.0-1**: desktop wallpapers split out of `x-release`, so
  headless installs (e.g. WSL) can install the X identity without the images.
  `x-release` lists it as an optdepend.
- **xfetch-git / xtop-git**: first signed publication of the X system tools
  (`xscriptordev/xfetch`, `xscriptordev/xtop`); installed by the X base.
- **x-scripts 0.1.0-23**: published signed (LICENSE MIT + audited deps); the
  0.1.0-22 artifact is retired.

### Changed
- **x-release 1.0-9**: GRUB defaults and `99-x-grub.hook` only touch the system
  when `/boot/grub` exists, so installing it on a headless system (WSL) no
  longer writes `/etc/default/grub`. systemd-boot entry branding is unchanged.


### Fixed
- **`SHA256SUMS`**: no longer includes its own hash or its stale signature
  (self-referencing checksums made `sha256sum -c` fail every time).
- **Version alignment**: `XBUILD` releases for `x-release` (8) and `x-dev` (2)
  now match their `PKGBUILD`s.

### Added
- **x-kde-settings**: X Plasma branding package with the `XDark` color scheme,
  `org.x.desktop` look-and-feel, X wallpaper package and the static X SDDM
  theme. Published as 1.0-1 to the signed `[x]` repository.

### Changed
- **x-kde-settings 1.0-2**: ships `/etc/skel/.config/kdeglobals` and a
  first-login Plasma autostart that applies the X global theme; bundled in the
  desktop test ISO (not published yet).
- **build-packages.sh**: builds `x-kde-settings` alongside `x-release` and
  `x-dev`.
- **Signing**: the `[x]` repository is required on the live ISO and the
  installed target (key shipped at `/etc/pacman.d/x-repo.pub`); only the build
  host keeps `SigLevel = Never`.

## [2026-02-01]
### Added
- **xtop**: Added `xtop-git` package to `packages/xtop/`.
- **xfetch**: Added `xfetch-git` package to `packages/xfetch/`.
- **CI**: Updated `build.yml` workflow to automatically find and index `.pkg.tar.zst` files from all subdirectories in `packages/`.
- **Docs**: Added `ROADMAP.md` and `CHANGELOG.md`.
