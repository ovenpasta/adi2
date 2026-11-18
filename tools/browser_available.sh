#!/usr/bin/env bash
#  Copyright (C) 2026 Aldo Nicolas Bruno
#  SPDX-License-Identifier: Apache-2.0
#
#  Whether extras/browser can be built here, offline: exits 0 if so, 1
#  with the reason on stdout if not, and 2 if extras/browser/alire.toml
#  has no AHT pin this reads, which is a configuration error, not a
#  reason to skip. It needs a POSIX host (AHT is POSIX-only), alr, and
#  the pinned AHT commit fetched and configured (alr -C extras/browser
#  build does both).
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BROWSER="${ROOT}/extras/browser"

case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) echo "the browser is POSIX-only"; exit 1 ;;
esac
if ! command -v alr > /dev/null; then
  echo "no alr"
  exit 1
fi
COMMIT="$(sed -n 's/^aht = .*commit = "\([0-9a-f]\{8,\}\)".*/\1/p' "${BROWSER}/alire.toml")"
if [[ $(printf '%s\n' "${COMMIT}" | grep -c .) -ne 1 ]]; then
  echo "extras/browser/alire.toml: no AHT pin by commit is readable"
  exit 2
fi
PIN="${BROWSER}/alire/cache/pins/aht_${COMMIT:0:8}"
if [[ ! -f "${PIN}/aht.gpr" || ! -d "${PIN}/config" ]]; then
  echo "AHT ${COMMIT:0:8} is not fetched (alr -C extras/browser build)"
  exit 1
fi
exit 0
