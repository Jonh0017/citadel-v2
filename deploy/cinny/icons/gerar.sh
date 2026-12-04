#!/usr/bin/env bash
# Gera os ícones do app a partir dos SVGs: PWA (PC e Android), iPhone e o .ico do atalho
# do Windows. Roda num contêiner descartável (Debian fixado por digest), sem instalar nada
# no servidor. Rodar de novo só se o logo mudar; os PNG/ICO gerados vão para o repo.
#   bash deploy/cinny/icons/gerar.sh
set -euo pipefail
dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
img="debian:trixie-slim@sha256:62bd423aeee912639ca8ee681c2b762cb3e25137e0a92b20be455898a9f034ad"

docker run --rm -v "$dir/..:/w" -w /w/icons "$img" bash -euc '
  apt-get update -qq
  apt-get install -y -qq --no-install-recommends librsvg2-bin imagemagick >/dev/null
  im=convert; command -v magick >/dev/null && im=magick
  install -d android
  for s in 36 48 72 96 144 192 256 384 512; do
    rsvg-convert -w "$s" -h "$s" ../citadel-logo.svg -o "android/android-chrome-${s}x${s}.png"
  done
  for s in 192 512; do rsvg-convert -w "$s" -h "$s" citadel-full.svg -o "citadel-maskable-$s.png"; done
  rsvg-convert -w 180 -h 180 citadel-full.svg -o citadel-apple-touch.png
  for s in 16 24 32 48 64 128 256; do rsvg-convert -w "$s" -h "$s" ../citadel-logo.svg -o "/tmp/ico-$s.png"; done
  "$im" /tmp/ico-16.png /tmp/ico-24.png /tmp/ico-32.png /tmp/ico-48.png /tmp/ico-64.png /tmp/ico-128.png /tmp/ico-256.png citadel.ico
'
ls -l "$dir" "$dir/android"
