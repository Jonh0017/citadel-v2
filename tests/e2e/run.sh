#!/usr/bin/env bash
# Citadel — teste de interface (modo dev): dois navegadores headless entram no Citadel,
# conversam no canal de texto e entram juntos no canal de voz; o LiveKit tem de ver os dois.
# Uso (root, no Debian): bash tests/e2e/run.sh [pasta-de-saída]
# Pré-requisitos: stack dev no ar, 'citadel smoke' já rodado (cria os usuários de teste) e
# o binário compilado no Windows:
#   $env:GOOS='linux'; $env:GOARCH='amd64'; $env:CGO_ENABLED='0'
#   go -C tests/e2e build -trimpath -o ../../dist/e2e-linux-amd64 .
set -euo pipefail

ROOT=/srv/citadel
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT="${1:-$ROOT/e2e-out}"
BIN="$REPO/dist/e2e-linux-amd64"

die() { echo "erro: $*" >&2; exit 1; }
[[ $EUID -eq 0 ]] || die "rode como root"
set -a
# shellcheck source=/dev/null
. "$ROOT/.env"
set +a
[[ $CITADEL_MODE == dev ]] || die "o teste de interface só roda no modo dev"
[[ -s $ROOT/dev-credentials.txt ]] || die "sem usuários de teste — rode: citadel smoke"
[[ -x $BIN || -f $BIN ]] || die "binário ausente: $BIN (veja o cabeçalho deste script)"

docker build -q -t citadel/e2e:local "$REPO/tests/e2e" >/dev/null
install -d -m 0700 "$OUT"
rm -f "$OUT"/*.png "$OUT"/console-*.txt "$OUT"/browser-*.log

docker run --rm --network host --shm-size=1g \
  -v "$BIN:/e2e:ro" \
  -v "$ROOT/dev-credentials.txt:/creds:ro" \
  -v "$ROOT/data/caddy/caddy/pki/authorities/local/root.crt:/ca.crt:ro" \
  -v "$OUT:/out" \
  -e CITADEL_DOMAIN -e LIVEKIT_API_KEY -e LIVEKIT_API_SECRET \
  --entrypoint /e2e citadel/e2e:local
echo "capturas em $OUT"
