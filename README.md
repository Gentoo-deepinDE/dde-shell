# dde-shell packaging source snapshot

This repository is not the upstream `dde-shell` project.  It is the
build-ready source snapshot shared by the Gentoo DDE overlay and the Ubuntu
`ubuntu-deepinde` PPA.

- Upstream: https://github.com/linuxdeepin/dde-shell
- Version: 6.3.0
- All overlay patches are already merged:
  - three-island fashion dock and tray layout;
  - notification card and bubble layout;
  - tray popup lifecycle;
  - dock keep-showing and solid-background behaviour;
  - Qt 6.10 build fixes (`QuickPrivate`, `DS_LIB`, blur branch).

The upstream README is kept as `README.upstream.md` for reference only.

Patches are maintained in
https://github.com/Gentoo-deepinDE/dde-overlay
(`dde-base/dde-shell/files/`) and must stay rebased on this version.  The
overlay's ebuild and the Ubuntu package pull this repository's tag directly;
they do not apply the patch series at build time.

Ubuntu packaging: https://github.com/Gentoo-deepinDE/ubuntu-dde
