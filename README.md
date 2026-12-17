# dde-shell

Shared, build-ready source snapshot for the DDE 6.3 desktop.

Upstream project: https://github.com/linuxdeepin/dde-shell
6.3.1 base: https://github.com/Fedora-Remix-DDE/dde-shell (commit bc45065fbc44f42275f02ec1077b50af0dce99ac)

This repository is **not** the upstream project page.  It exists so the same
source tree can be consumed by both targets of this project: the Gentoo
overlay and the Ubuntu 26.04 packaging.

- Gentoo: https://github.com/Gentoo-deepinDE/dde-overlay
- Ubuntu 26.04: https://github.com/Gentoo-deepinDE/ubuntu-dde

The patches maintained in `dde-overlay` are already merged here, and the tree
contains no `debian/` directory.  Debian packaging lives in
`ubuntu-dde/packages/dde-shell/debian/`.  Upstream README files are kept as
`README.upstream*.md`.
