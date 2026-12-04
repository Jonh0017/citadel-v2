#!/usr/bin/env bash
# Citadel — operação do servidor. Roda como root no Debian (WSL2 hoje, nativo amanhã).
#
#   citadel.sh install             copia deploy/ do repo para /srv/citadel (não toca .env, config/, data/)
#   citadel.sh init dev            cria /srv/citadel/.env de teste local (*.citadel.localhost)
#   citadel.sh init prod <dominio> cria /srv/citadel/.env de produção (domínio real, IP da VPN; pede o token da deSEC)
#   citadel.sh render              gera config/ a partir de templates/ + .env
#   citadel.sh up                  render + sobe a stack (constrói o Caddy na 1ª vez)
#   citadel.sh down | ps | logs [serviço]
#   citadel.sh ready               silencioso: 0 se tudo está de pé e saudável (atalho do Windows)
#   citadel.sh admin <usuario>     cria o ADM Master (a senha é pedida no terminal; no dev é gerada
#                                  e guardada em dev-credentials.txt)
#   citadel.sh demo [admin]        (dev) servidor de demonstração do ADM Master, com teste1 (ADM) e teste2
#   citadel.sh doctor              checagens ponta a ponta (endpoints, bloqueios, isolamento)
#   citadel.sh smoke               (dev) usuários de teste: login, sala E2EE e token de chamada
#   citadel.sh backup              pg_dump + mídia + chaves (cifrado com age se configurado)
#   citadel.sh vpn-direct <IP-fixo>  VPN direta: IP fixo da operadora + port-forward (docs/rede-vpn.md)
#   citadel.sh vpn-peer <nome> <IP> [endpoint]  adiciona um dispositivo (config + QR) | vpn-revoke <nome>
#                                  endpoint: só p/ aparelho na rede de casa no caminho A (IP local do PC:51820)
#   citadel.sh vpn-setup [<chave-pub-VPS> <IP-VPS>]  VPN com relé cego numa VPS
#   citadel.sh relay-key           chave SSH (comentário neutro) para criar a VPS
#   citadel.sh relay-provision <IP-VPS> [usuario]  configura a VPS por SSH e liga a VPN
#   citadel.sh reset-dev           (dev) apaga dados e segredos de teste
set -euo pipefail

ROOT="${CITADEL_ROOT:-/srv/citadel}"
ENV_FILE="$ROOT/.env"
SYNAPSE_UID=991
DEV_CA="$ROOT/data/caddy/caddy/pki/authorities/local/root.crt" # CA interna do Caddy (só modo dev)

die() { echo "erro: $*" >&2; exit 1; }
log() { printf '==> %s\n' "$*"; }
need_root() { [[ $EUID -eq 0 ]] || die "rode como root (sudo)"; }
compose() { docker compose --project-directory "$ROOT" -f "$ROOT/compose.yaml" --env-file "$ENV_FILE" "$@"; }
mkdir_once() { [[ -d $1 ]] || install -d "${@:2}" "$1"; }

# Alfanumérico (sem escapes em YAML/JSON). Lê um bloco fixo para não depender de SIGPIPE.
gen_secret() {
  local n="${1:-48}" s=""
  while ((${#s} < n)); do s+="$(head -c 512 /dev/urandom | tr -dc 'A-Za-z0-9')"; done
  printf '%s' "${s:0:n}"
}

load_env() {
  [[ -f $ENV_FILE ]] || die "$ENV_FILE não existe — rode: citadel.sh init dev"
  set -a
  # shellcheck source=/dev/null
  . "$ENV_FILE"
  set +a
}

cmd_install() {
  need_root
  local repo
  repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
  [[ -f $repo/deploy/compose.yaml ]] || die "rode a partir do repositório: bash scripts/citadel.sh install"
  log "instalando $repo/deploy -> $ROOT"
  install -d -m 0750 "$ROOT" "$ROOT/bin" "$ROOT/config" "$ROOT/data" "$ROOT/backups"
  # --chmod: arquivos vindos de /mnt/c chegam como 0777; normaliza.
  rsync -rlt --delete --chmod=D0750,F0640 "$repo/deploy/caddy/" "$ROOT/caddy/"
  rsync -rlt --delete --chmod=D0750,F0640 "$repo/deploy/cinny/" "$ROOT/cinny/"
  rsync -rlt --delete --chmod=D0750,F0640 "$repo/deploy/templates/" "$ROOT/templates/"
  rsync -rlt --delete --chmod=D0750,F0640 "$repo/deploy/vpn/" "$ROOT/vpn-templates/"
  install -m 0640 "$repo/deploy/compose.yaml" "$ROOT/compose.yaml"
  install -m 0750 "$repo/scripts/citadel.sh" "$ROOT/bin/citadel"
  ln -sf "$ROOT/bin/citadel" /usr/local/sbin/citadel
  if [[ -f $repo/dist/citadel-cli-linux-amd64 ]]; then
    install -m 0750 "$repo/dist/citadel-cli-linux-amd64" "$ROOT/bin/citadel-cli"
    ln -sf "$ROOT/bin/citadel-cli" /usr/local/sbin/citadel-cli
  fi
  log "ok — próximo: citadel init dev  (ou: citadel init prod <dominio>)"
}

cmd_init() {
  need_root
  local mode="${1:-}" domain="${2:-}" bind_ip lk_bind lk_node skip_tls token=""
  [[ -f $ENV_FILE ]] && die "$ENV_FILE já existe; segredos nunca são regerados por cima (teste: citadel reset-dev)"
  case $mode in
    dev)
      domain="citadel.localhost" bind_ip="127.0.0.1" lk_bind="0.0.0.0" lk_node="auto"
      skip_tls="YES_I_KNOW_WHAT_I_AM_DOING" ;;
    prod)
      [[ -n $domain ]] || die "uso: citadel init prod <dominio>"
      bind_ip="${CITADEL_VPN_IP:-10.73.0.1}" lk_bind="$bind_ip" lk_node="$bind_ip" skip_tls=""
      # O token só passa pelo terminal do Chefe: nunca fica no histórico nem aparece na tela.
      if [[ -t 0 ]]; then
        read -rsp "Token da deSEC (não aparece na tela; Enter para preencher depois): " token
        echo
        [[ -z $token || $token =~ ^[A-Za-z0-9_-]+$ ]] || die "o token tem caracteres inesperados"
      fi ;;
    *) die "uso: citadel init dev | citadel init prod <dominio>" ;;
  esac
  install -d -m 0750 "$ROOT"
  umask 077
  cat >"$ENV_FILE" <<EOF
# Citadel — gerado por 'citadel init' em $(date -u +%FT%TZ).
# SEGREDO: nunca sai deste servidor (nem para o Windows/OneDrive, nem para IA nenhuma).
CITADEL_MODE=$mode
CITADEL_DOMAIN=$domain
CITADEL_BIND_IP=$bind_ip
LIVEKIT_BIND_IP=$lk_bind
LIVEKIT_NODE_IP=$lk_node
TZ=America/Sao_Paulo
LK_JWT_INSECURE_SKIP_VERIFY_TLS=$skip_tls
POSTGRES_PASSWORD=$(gen_secret 48)
SYNAPSE_REGISTRATION_SHARED_SECRET=$(gen_secret 64)
SYNAPSE_MACAROON_SECRET_KEY=$(gen_secret 64)
SYNAPSE_FORM_SECRET=$(gen_secret 64)
LIVEKIT_API_KEY=API$(gen_secret 13)
LIVEKIT_API_SECRET=$(gen_secret 48)
DESEC_TOKEN=$token
BACKUP_AGE_RECIPIENT=
EOF
  chmod 600 "$ENV_FILE"
  log "criado $ENV_FILE (modo $mode, domínio $domain)"
  if [[ $mode == prod && -z $token ]]; then log "preencha DESEC_TOKEN em $ENV_FILE antes do 'citadel up'"; fi
}

# O server_name é permanente: impede subir com domínio diferente do que criou o banco.
guard_server_name() {
  local f="$ROOT/data/.server_name"
  if [[ -f $f ]]; then
    [[ $(<"$f") == "$CITADEL_DOMAIN" ]] ||
      die "o banco foi criado para '$(<"$f")', mas o .env diz '$CITADEL_DOMAIN' (server_name é permanente)"
  else
    printf '%s\n' "$CITADEL_DOMAIN" >"$f"
  fi
}

render_file() { # origem destino modo dono
  local tmp
  tmp="$(mktemp "$2.XXXXXX")"
  envsubst "$TEMPLATE_VARS" <"$1" >"$tmp"
  chmod "$3" "$tmp"
  chown "$4" "$tmp"
  mv -f "$tmp" "$2"
}

ensure_signing_key() {
  local key="$ROOT/data/synapse/keys/$CITADEL_DOMAIN.signing.key"
  [[ -s $key ]] && return 0
  log "gerando a chave de assinatura do Synapse"
  compose run --rm --no-deps --user "$SYNAPSE_UID:$SYNAPSE_UID" --entrypoint python synapse \
    -m synapse.app.homeserver --config-path /config/homeserver.yaml --generate-keys
  [[ -s $key ]] || die "falha ao gerar $key"
  chmod 0600 "$key"
}

cmd_render() {
  need_root
  load_env
  # Dev (auto): o LiveKit anuncia 127.0.0.1. O navegador do Windows só alcança o WSL pelo
  # localhost (TCP, via relé do WSL): o firewall do Hyper-V bloqueia o IP do WSL — e deve continuar
  # bloqueando. Dentro do WSL o 127.0.0.1 também serve (UDP inclusive).
  if [[ $LIVEKIT_NODE_IP == auto ]]; then
    LIVEKIT_NODE_IP=127.0.0.1
    export LIVEKIT_NODE_IP
  fi
  # Teste: info (diagnóstico). Produção: warn (o info grava o IP de cada participante).
  LIVEKIT_LOG_LEVEL=warn
  [[ $CITADEL_MODE == dev ]] && LIVEKIT_LOG_LEVEL=info
  export LIVEKIT_LOG_LEVEL
  local d
  for d in data data/postgres data/caddy; do mkdir_once "$ROOT/$d" -m 0700; done
  mkdir_once "$ROOT/data/synapse" -m 0750 -o "$SYNAPSE_UID" -g "$SYNAPSE_UID"
  mkdir_once "$ROOT/data/synapse/keys" -m 0700 -o "$SYNAPSE_UID" -g "$SYNAPSE_UID"
  guard_server_name

  TEMPLATE_VARS='${CITADEL_DOMAIN} ${POSTGRES_PASSWORD} ${SYNAPSE_REGISTRATION_SHARED_SECRET} ${SYNAPSE_MACAROON_SECRET_KEY} ${SYNAPSE_FORM_SECRET} ${LIVEKIT_API_KEY} ${LIVEKIT_API_SECRET} ${LIVEKIT_NODE_IP} ${LIVEKIT_LOG_LEVEL}'
  local t="$ROOT/templates" c="$ROOT/config"
  install -d -m 0750 -g "$SYNAPSE_UID" "$c/synapse"
  install -d -m 0755 "$c/element-web" "$c/cinny"
  install -d -m 0750 "$c/livekit"
  render_file "$t/synapse/homeserver.yaml.tmpl" "$c/synapse/homeserver.yaml" 0640 "root:$SYNAPSE_UID"
  install -m 0640 -g "$SYNAPSE_UID" "$t/synapse/log.config" "$c/synapse/log.config"
  if [[ $CITADEL_MODE == dev ]]; then
    install -m 0640 -g "$SYNAPSE_UID" "$t/synapse/zz-dev.yaml" "$c/synapse/zz-dev.yaml"
  else
    rm -f "$c/synapse/zz-dev.yaml" # produção: limites de login padrão (anti força bruta)
  fi
  render_file "$t/element-web/config.json.tmpl" "$c/element-web/config.json" 0644 root:root
  render_file "$t/cinny/config.json.tmpl" "$c/cinny/config.json" 0644 root:root
  render_file "$t/livekit/livekit.yaml.tmpl" "$c/livekit/livekit.yaml" 0640 root:root
  jq empty "$c/element-web/config.json" || die "config.json do Element Web inválido"
  jq empty "$c/cinny/config.json" || die "config.json do Cinny inválido"
  ensure_signing_key
  log "configs geradas em $c (LiveKit anuncia $LIVEKIT_NODE_IP)"
}

# Configs montadas como arquivo não recriam o contêiner quando mudam: compara a soma
# de verificação com a da última subida e reinicia só o serviço afetado.
restart_if_changed() { # serviço caminho...
  local svc=$1 sum mark="$ROOT/data/.cfgsum-$1"
  shift
  sum="$(find "$@" -type f -exec sha256sum {} + | sort | sha256sum | cut -c1-16)"
  if [[ -f $mark && $(<"$mark") != "$sum" ]]; then
    log "configuração de $svc mudou: reiniciando"
    compose restart "$svc" >/dev/null
  fi
  printf '%s\n' "$sum" >"$mark"
}

cmd_up() {
  cmd_render
  compose up -d --build --remove-orphans
  restart_if_changed caddy "$ROOT/caddy"
  restart_if_changed synapse "$ROOT/config/synapse"
  restart_if_changed livekit "$ROOT/config/livekit"
  # Só termina com tudo saudável: o doctor (ou um usuário) logo em seguida não pega 502.
  log "esperando os serviços ficarem saudáveis"
  compose up -d --wait --wait-timeout 180 >/dev/null
  compose ps
}

# Para o atalho: responde rápido se dá para abrir a interface sem passar pelo 'up'.
cmd_ready() {
  need_root
  load_env
  local want ok
  want="$(compose config --services | wc -l)"
  ok="$(compose ps --format '{{.State}} {{.Health}}' | awk '$1 == "running" && ($2 == "" || $2 == "healthy")' | wc -l)"
  ((want > 0 && ok == want)) || return 1
  # Config de antes de 31/10 anunciava o IP do eth0, inalcançável do Windows: força o 'up'.
  if [[ $LIVEKIT_NODE_IP == auto ]]; then
    grep -qF 'node_ip: "127.0.0.1"' "$ROOT/config/livekit/livekit.yaml"
  fi
}

DEV_CREDS="$ROOT/dev-credentials.txt"

# Teste: teste1 e teste2 sempre nas duas primeiras linhas (o smoke e o e2e leem assim).
ensure_test_users() {
  local u pw
  [[ -s $DEV_CREDS ]] && return 0
  umask 077
  for u in teste1 teste2; do
    pw="$(gen_secret 24)"
    compose exec -T synapse register_new_matrix_user --no-admin -u "$u" -p "$pw" \
      -c /config/homeserver.yaml http://localhost:8008 >/dev/null
    printf '%s %s\n' "$u" "$pw" >>"$DEV_CREDS"
  done
  log "usuários de teste criados (credenciais em $DEV_CREDS, modo 600)"
}

cmd_admin() {
  need_root
  load_env
  local user="${1:-}" pw
  [[ $user =~ ^[a-z0-9._=-]+$ ]] || die "uso: citadel admin <usuario>   (só a parte local, ex.: chefe)"
  if [[ $CITADEL_MODE == dev ]]; then
    # Conta de TESTE: a senha é gerada e fica com as dos usuários de teste; some no reset-dev.
    ensure_test_users
    grep -q "^$user " "$DEV_CREDS" && die "@$user já existe no teste (senha em $DEV_CREDS)"
    pw="$(gen_secret 24)"
    compose exec -T synapse register_new_matrix_user --admin -u "$user" -p "$pw" \
      -c /config/homeserver.yaml http://localhost:8008 >/dev/null
    umask 077
    printf '%s %s\n' "$user" "$pw" >>"$DEV_CREDS"
    log "ADM Master de teste @$user:$CITADEL_DOMAIN criado (senha em $DEV_CREDS)"
    return 0
  fi
  log "criando o ADM Master @$user:$CITADEL_DOMAIN — a senha é digitada por você e não fica gravada"
  compose exec synapse register_new_matrix_user --admin -u "$user" -c /config/homeserver.yaml http://localhost:8008
}

# Cliente da API pela porta administrativa local (sem TLS, só neste servidor).
local_api() { # método caminho token [json]
  curl -sS -m 15 -X "$1" "http://127.0.0.1:8008/_matrix/client/v3$2" -H "Authorization: Bearer $3" \
    -H 'Content-Type: application/json' -d "${4:-{\}}"
}
dev_login() { # usuario -> token
  local pw
  pw="$(awk -v u="$1" '$1 == u {print $2; exit}' "$DEV_CREDS")"
  [[ -n $pw ]] || die "@$1 não está em $DEV_CREDS"
  curl -sS -m 15 -X POST http://127.0.0.1:8008/_matrix/client/v3/login -H 'Content-Type: application/json' \
    -d "$(jq -nc --arg u "$1" --arg p "$pw" '{type:"m.login.password",identifier:{type:"m.id.user",user:$u},password:$p,initial_device_display_name:"citadel-demo"}')" |
    jq -r '.access_token // empty'
}

# Servidor estilo Discord do ADM Master, para testar a hierarquia (§5 do CLAUDE.md):
# teste1 é ADM (PL 50, modera e posta em #avisos), teste2 é usuário comum (PL 0).
cmd_demo() {
  need_root
  load_env
  [[ $CITADEL_MODE == dev ]] || die "demo só existe no modo dev (em produção o ADM Master cria os canais pela interface)"
  local admin="${1:-chefe}" d="$CITADEL_DOMAIN" mark="$ROOT/data/.demo-space" ta t1 t2 space room name pl r
  grep -q "^$admin " "$DEV_CREDS" 2>/dev/null || die "crie antes o ADM Master de teste: citadel admin $admin"
  ta="$(dev_login "$admin")" t1="$(dev_login teste1)" t2="$(dev_login teste2)"
  [[ -n $ta && -n $t1 && -n $t2 ]] || die "login de teste falhou"
  local u1="@teste1:$d" u2="@teste2:$d" rooms=()
  if [[ -f $mark ]] && local_api GET "/joined_rooms" "$ta" | jq -e --arg s "$(<"$mark")" '.joined_rooms | index($s)' >/dev/null; then
    log "servidor de demonstração já existe ($(<"$mark"))"
  else
    # Sala v12 (padrão do Synapse 1.164): o criador tem poder acima de 100 e não pode constar em "users".
    pl="$(jq -nc --arg m "$u1" '{users:{($m):50}}')"
    space="$(local_api POST /createRoom "$ta" "$(jq -nc --argjson pl "$pl" --arg i1 "$u1" --arg i2 "$u2" \
      '{name:"Citadel",topic:"servidor de demonstração",preset:"private_chat",creation_content:{type:"m.space"},
        invite:[$i1,$i2],power_level_content_override:($pl + {events_default:50})}')" | jq -r '.room_id // empty')"
    [[ $space == '!'* ]] || die "não consegui criar o espaço"
    local base
    base="$(jq -nc --arg s "$space" --arg d "$d" '[{type:"m.space.parent",state_key:$s,content:{canonical:true,via:[$d]}},
      {type:"m.room.join_rules",state_key:"",content:{join_rule:"restricted",allow:[{type:"m.room_membership",room_id:$s}]}}]')"
    # nome|tópico|tipo (texto, avisos = só ADM posta, voz)
    while IFS='|' read -r name topic kind; do
      case $kind in
        texto) r="$(jq -nc --arg n "$name" --arg t "$topic" --argjson st "$base" --argjson pl "$pl" \
          '{name:$n,topic:$t,preset:"private_chat",initial_state:$st,power_level_content_override:$pl}')" ;;
        avisos) r="$(jq -nc --arg n "$name" --arg t "$topic" --argjson st "$base" --argjson pl "$pl" \
          '{name:$n,topic:$t,preset:"private_chat",initial_state:$st,power_level_content_override:($pl + {events_default:50})}')" ;;
        voz) r="$(jq -nc --arg n "$name" --arg t "$topic" --argjson st "$base" --argjson pl "$pl" \
          '{name:$n,topic:$t,preset:"private_chat",creation_content:{type:"org.matrix.msc3417.call"},
            initial_state:($st + [{type:"org.matrix.msc3401.call",state_key:"",content:{}}]),
            power_level_content_override:($pl + {events:{"org.matrix.msc3401.call.member":0}})}')" ;;
      esac
      room="$(local_api POST /createRoom "$ta" "$r" | jq -r '.room_id // empty')"
      [[ $room == '!'* ]] || die "não consegui criar o canal $name"
      local_api PUT "/rooms/$space/state/m.space.child/$room" "$ta" "$(jq -nc --arg d "$d" '{via:[$d],suggested:true}')" >/dev/null
      rooms+=("$room")
    done <<'EOF'
geral|conversa geral|texto
jogos|combinar partidas|texto
avisos|só ADM posta aqui|avisos
Voz geral|canal de voz|voz
Jogando|voz durante o jogo|voz
EOF
    printf '%s\n' "$space" >"$mark"
    log "servidor de demonstração criado: Citadel (#geral, #jogos, #avisos, Voz geral, Jogando)"
  fi
  space="$(<"$mark")"
  mapfile -t rooms < <(local_api GET "/rooms/$space/state" "$ta" | jq -r '.[] | select(.type == "m.space.child") | .state_key')
  for r in "$space" "${rooms[@]}"; do
    local_api POST "/join/$r" "$t1" >/dev/null
    local_api POST "/join/$r" "$t2" >/dev/null
  done
  for r in "$ta" "$t1" "$t2"; do local_api POST /logout "$r" >/dev/null; done
  log "teste1 (ADM) e teste2 (usuário) estão no servidor — entre como @$admin pelo ícone Citadel"
}

# curl apontando os nomes públicos para o IP onde o Caddy escuta (dispensa DNS).
CURL_OPTS=()
setup_curl() {
  local d="$CITADEL_DOMAIN" ip="$CITADEL_BIND_IP" h
  CURL_OPTS=(-sS -m 15)
  for h in "$d" "chat.$d" "element.$d" "matrix.$d" "rtc.$d"; do CURL_OPTS+=(--resolve "$h:443:$ip"); done
  if [[ $CITADEL_MODE == dev ]]; then
    [[ -f $DEV_CA ]] || die "CA interna do Caddy não encontrada em $DEV_CA (o Caddy já subiu?)"
    CURL_OPTS+=(--cacert "$DEV_CA")
  fi
}
api() { curl "${CURL_OPTS[@]}" "$@"; }

cmd_doctor() {
  need_root
  load_env
  setup_curl
  local d="$CITADEL_DOMAIN" fails=0
  check() { # descrição código-esperado url [opções curl...]
    local desc=$1 want=$2 url=$3 got
    shift 3
    got=$(curl "${CURL_OPTS[@]}" -o /dev/null -w '%{http_code}' "$@" "$url" 2>/dev/null || true)
    if [[ $got == "$want" ]]; then
      printf '  ok     %-46s %s\n' "$desc" "$got"
    else
      printf '  FALHA  %-46s esperado %s, veio %s\n' "$desc" "$want" "$got"
      fails=$((fails + 1))
    fi
  }
  log "contêineres"
  compose ps --format 'table {{.Service}}\t{{.State}}\t{{.Status}}'
  log "endpoints (via $CITADEL_BIND_IP)"
  check "well-known client" 200 "https://$d/.well-known/matrix/client"
  check "well-known server" 200 "https://$d/.well-known/matrix/server"
  check "Interface (Cinny)" 200 "https://chat.$d/"
  check "Cinny config.json" 200 "https://chat.$d/config.json"
  check "Element Web (reserva)" 200 "https://element.$d/"
  check "Element Web config.json" 200 "https://element.$d/config.json"
  check "Synapse /versions" 200 "https://matrix.$d/_matrix/client/versions"
  check "lk-jwt /healthz" 200 "https://rtc.$d/livekit/jwt/healthz"
  check "LiveKit SFU" 200 "https://rtc.$d/livekit/sfu/"
  log "bloqueios (precisam dar 404)"
  check "Admin API pela rede" 404 "https://matrix.$d/_synapse/admin/v1/server_version"
  check "API de federação" 404 "https://matrix.$d/_matrix/federation/v1/version"
  check "API de chaves (federação)" 404 "https://matrix.$d/_matrix/key/v2/server"
  log "porta administrativa local"
  check "Admin API em 127.0.0.1:8008" 200 "http://127.0.0.1:8008/_synapse/admin/v1/server_version"
  log "isolamento de rede"
  if compose exec -T synapse python -c "import urllib.request as u; u.urlopen('https://example.com', timeout=5)" >/dev/null 2>&1; then
    echo "  FALHA  Synapse conseguiu acessar a internet"
    fails=$((fails + 1))
  else
    echo "  ok     Synapse sem saída para a internet"
  fi
  ((fails == 0)) || die "$fails checagem(ns) falharam"
  log "tudo certo"
}

cmd_smoke() {
  need_root
  load_env
  [[ $CITADEL_MODE == dev ]] || die "smoke só roda no modo dev (cria usuários de teste)"
  setup_curl
  local d="$CITADEL_DOMAIN" hs="https://matrix.$CITADEL_DOMAIN" creds="$DEV_CREDS"
  ensure_test_users
  local u1 p1 u2 p2 l1 l2 t1 t2 dev1 room enc oid sfu
  read -r u1 p1 < <(sed -n 1p "$creds")
  read -r u2 p2 < <(sed -n 2p "$creds")
  login() {
    api -X POST "$hs/_matrix/client/v3/login" -H 'Content-Type: application/json' \
      -d "$(jq -nc --arg u "$1" --arg p "$2" '{type:"m.login.password",identifier:{type:"m.id.user",user:$u},password:$p,initial_device_display_name:"citadel-smoke"}')"
  }
  l1="$(login "$u1" "$p1")"
  t1="$(jq -r '.access_token // empty' <<<"$l1")"
  dev1="$(jq -r '.device_id // empty' <<<"$l1")"
  [[ -n $t1 ]] || die "login de $u1 falhou: $l1"
  echo "  ok     login @$u1:$d"
  l2="$(login "$u2" "$p2")"
  t2="$(jq -r '.access_token // empty' <<<"$l2")"
  [[ -n $t2 ]] || die "login de $u2 falhou: $l2"
  echo "  ok     login @$u2:$d"

  room="$(api -X POST "$hs/_matrix/client/v3/createRoom" -H "Authorization: Bearer $t1" -H 'Content-Type: application/json' \
    -d "$(jq -nc --arg i "@$u2:$d" '{preset:"private_chat",name:"smoke",invite:[$i]}')" | jq -r '.room_id // empty')"
  [[ $room == '!'* ]] || die "createRoom falhou"
  echo "  ok     sala criada $room"
  enc="$(api "$hs/_matrix/client/v3/rooms/$room/state/m.room.encryption" -H "Authorization: Bearer $t1" | jq -r '.algorithm // empty')"
  [[ $enc == m.megolm.v1.aes-sha2 ]] || die "sala nova sem E2EE (veio '$enc')"
  echo "  ok     E2EE ligado por padrão ($enc)"
  api -X POST "$hs/_matrix/client/v3/join/$room" -H "Authorization: Bearer $t2" -H 'Content-Type: application/json' -d '{}' >/dev/null
  echo "  ok     @$u2 entrou na sala"

  echo "  info   rtc/transports: $(api "$hs/_matrix/client/unstable/org.matrix.msc4143/rtc/transports" -H "Authorization: Bearer $t1" | jq -c . 2>/dev/null)"
  oid="$(api -X POST "$hs/_matrix/client/v3/user/@$u1:$d/openid/request_token" -H "Authorization: Bearer $t1" -H 'Content-Type: application/json' -d '{}')"
  sfu="$(api -X POST "https://rtc.$d/livekit/jwt/sfu/get" -H 'Content-Type: application/json' \
    -d "$(jq -nc --arg r "$room" --argjson o "$oid" --arg dv "$dev1" '{room:$r,openid_token:$o,device_id:$dv}')")"
  [[ $(jq -r '.jwt // empty' <<<"$sfu") == ey* ]] || die "lk-jwt não emitiu token: $sfu"
  echo "  ok     lk-jwt emitiu token de chamada (SFU: $(jq -r .url <<<"$sfu"))"

  api -X POST "$hs/_matrix/client/v3/logout" -H "Authorization: Bearer $t1" -H 'Content-Type: application/json' -d '{}' >/dev/null
  api -X POST "$hs/_matrix/client/v3/logout" -H "Authorization: Bearer $t2" -H 'Content-Type: application/json' -d '{}' >/dev/null
  log "smoke ok"
}

cmd_backup() {
  need_root
  load_env
  local ts dir item
  local -a items=()
  ts="$(date +%Y%m%d-%H%M%S)"
  dir="$ROOT/backups/$ts"
  umask 077
  install -d -m 0700 "$dir"
  log "pg_dump (consistente com o banco rodando)"
  compose exec -T postgres pg_dump -U synapse -d synapse -Fc >"$dir/synapse.pgdump"
  log "mídia, chaves e configuração (o Postgres NUNCA é copiado por tar)"
  for item in .env data/.server_name data/synapse/keys data/synapse/media_store config; do
    [[ -e $ROOT/$item ]] && items+=("$item")
  done
  tar -C "$ROOT" -cf "$dir/arquivos.tar" "${items[@]}"
  (cd "$dir" && sha256sum synapse.pgdump arquivos.tar >SHA256SUMS)
  if [[ -n ${BACKUP_AGE_RECIPIENT:-} ]]; then
    tar -C "$ROOT/backups" -cf - "$ts" | age -r "$BACKUP_AGE_RECIPIENT" -o "$ROOT/backups/citadel-$ts.tar.age"
    rm -rf "$dir"
    log "backup cifrado: $ROOT/backups/citadel-$ts.tar.age"
  else
    log "AVISO: backup em texto claro em $dir — defina BACKUP_AGE_RECIPIENT para cifrar"
  fi
  # Retenção: os 7 mais recentes.
  find "$ROOT/backups" -mindepth 1 -maxdepth 1 -printf '%T@ %p\n' | sort -rn | tail -n +8 | cut -d' ' -f2- | xargs -r rm -rf
}

VPN_DIR="$ROOT/vpn"
is_ipv4() { [[ $1 =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]]; }

# Comum aos dois caminhos: chave e config do wg0, firewall dos túneis e ordem de boot do Docker.
vpn_base() { # mtu-do-wg0
  local d="$VPN_DIR" t="$ROOT/vpn-templates"
  command -v wg >/dev/null || die "wireguard-tools ausente (rode scripts/wsl/bootstrap.sh)"
  install -d -m 0700 "$d"
  umask 077
  [[ -s $d/wg0.key ]] || wg genkey >"$d/wg0.key"
  if [[ ! -f $d/wg0.conf ]]; then
    WG0_PRIVATE_KEY="$(<"$d/wg0.key")" WG0_MTU="$1" envsubst '${WG0_PRIVATE_KEY} ${WG0_MTU}' <"$t/wg0.conf.tmpl" >"$d/wg0.conf"
  fi
  # Trocar de caminho (A <-> B) muda o MTU: no arquivo e na interface já no ar.
  sed -i "s/^MTU = .*/MTU = $1/" "$d/wg0.conf"
  if ip link show wg0 >/dev/null 2>&1; then ip link set dev wg0 mtu "$1"; fi
  install -m 0600 "$t/citadel-vpn.nft" "$d/citadel-vpn.nft"
  nft -c -f "$d/citadel-vpn.nft" || die "regras nftables inválidas"
  install -d -m 0700 /etc/wireguard
  ln -sf "$d/wg0.conf" /etc/wireguard/wg0.conf

  cat >/etc/systemd/system/citadel-vpn-firewall.service <<EOF
[Unit]
Description=Citadel - firewall dos tuneis (wg0 e wg-relay)
Before=wg-quick@wg0.service wg-quick@wg-relay.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/sbin/nft -f $d/citadel-vpn.nft
ExecStop=/usr/sbin/nft destroy table inet citadel_vpn

[Install]
WantedBy=multi-user.target
EOF
  # O Docker publica portas no IP do wg0: a interface precisa existir antes dos contêineres.
  install -d /etc/systemd/system/docker.service.d
  cat >/etc/systemd/system/docker.service.d/citadel-vpn.conf <<'EOF'
[Unit]
Wants=wg-quick@wg0.service
After=wg-quick@wg0.service
EOF
  systemctl daemon-reload
}

# Endpoint que vai na config de cada membro. Se mudar, as configs já entregues param de funcionar.
set_endpoint() {
  local f="$VPN_DIR/endpoint" old=""
  [[ -f $f ]] && old="$(<"$f")"
  printf '%s\n' "$1" >"$f"
  if [[ -n $old && $old != "$1" ]] && compgen -G "$VPN_DIR/peers/*.conf" >/dev/null; then
    log "AVISO: endpoint mudou ($old -> $1): reemita as configs já entregues (vpn-revoke + vpn-peer)"
  fi
}

# Caminho B (VPS relé). Sem argumentos: gera as chaves e diz o que rodar na VPS.
# Com a chave e o IP da VPS: liga wg0 + wg-relay + firewall.
cmd_vpn_setup() {
  need_root
  local d="$VPN_DIR" t="$ROOT/vpn-templates" vps_pub="${1:-}" vps_ip="${2:-}"
  install -d -m 0700 "$d"
  umask 077
  [[ -s $d/wg0.key ]] || wg genkey >"$d/wg0.key"
  [[ -s $d/wg-relay.key ]] || wg genkey >"$d/wg-relay.key"
  if [[ -z $vps_pub || -z $vps_ip ]]; then
    log "chaves do servidor prontas em $d (modo 600)"
    echo "1) Na VPS (Debian 13 ou Ubuntu, como root): bash setup-relay.sh $(wg pubkey <"$d/wg-relay.key")"
    echo "2) Aqui: citadel vpn-setup <chave-pública-que-a-VPS-imprimir> <IP-público-da-VPS>"
    return 0
  fi
  [[ $vps_pub =~ ^[A-Za-z0-9+/]{43}=$ ]] || die "chave pública da VPS inválida"
  is_ipv4 "$vps_ip" || die "IP da VPS inválido"
  vpn_base 1340 # o tráfego dos membros viaja dentro de um 2º túnel: 1420 - 80
  WG_RELAY_PRIVATE_KEY="$(<"$d/wg-relay.key")" VPS_RELAY_PUBLIC_KEY="$vps_pub" VPS_PUBLIC_IP="$vps_ip" \
    envsubst '${WG_RELAY_PRIVATE_KEY} ${VPS_RELAY_PUBLIC_KEY} ${VPS_PUBLIC_IP}' <"$t/wg-relay.conf.tmpl" >"$d/wg-relay.conf"
  ln -sf "$d/wg-relay.conf" /etc/wireguard/wg-relay.conf
  set_endpoint "$vps_ip:51820"
  systemctl enable --now citadel-vpn-firewall wg-quick@wg0 >/dev/null
  # Reprovisionar (VPS nova = chave e IP novos) exige reiniciar o túnel, não só "garantir que está de pé".
  systemctl enable wg-quick@wg-relay >/dev/null
  systemctl restart wg-quick@wg-relay
  log "VPN no ar (relé). Endpoint dos membros: $vps_ip:51820 — adicionar membro: citadel vpn-peer <nome> <IP>"
  wait_relay_handshake
}

# O túnel até a VPS fechou o handshake? A casa manda keepalive a cada 25 s; costuma sair em 1–2 s.
wait_relay_handshake() {
  local _ t
  for _ in $(seq 1 20); do
    t="$(wg show wg-relay latest-handshakes 2>/dev/null | awk '{print $2; exit}')"
    if ((${t:-0} > 0)); then
      log "túnel até a VPS no ar (handshake ok)"
      return 0
    fi
    sleep 1
  done
  log "AVISO: sem handshake com a VPS em 20 s — confira a regra UDP 51820-51821 no firewall do provedor (docs/vps-oracle.md §4)"
  return 1
}

# Caminho A (ADR-025): o wg0 escuta direto; a operadora entrega IP fixo e o roteador
# encaminha UDP 51820 para o PC (scripts/windows/Enable-CitadelDirect.ps1 prepara o Windows).
cmd_vpn_direct() {
  need_root
  local ip="${1:-}"
  is_ipv4 "$ip" || die "uso: citadel vpn-direct <IP-público-fixo>"
  vpn_base 1420
  set_endpoint "$ip:51820"
  # Vindo do caminho B: o túnel até a VPS deixa de ser usado.
  if systemctl is-enabled --quiet wg-quick@wg-relay 2>/dev/null; then systemctl disable --now wg-quick@wg-relay; fi
  systemctl enable --now citadel-vpn-firewall wg-quick@wg0
  log "VPN no ar (direta). Endpoint dos membros: $ip:51820 — adicionar membro: citadel vpn-peer <nome> <IP>"
}

# Membro em um comando: gera chaves + PSK, grava a config dele, acrescenta o [Peer], aplica e mostra o QR.
cmd_vpn_peer() {
  need_root
  local name="${1:-}" ip="${2:-}" endpoint="${3:-}" d="$VPN_DIR"
  [[ -n $name && -n $ip ]] || die "uso: citadel vpn-peer <nome-neutro> <10.73.0.X> [IP-local-do-PC:51820]"
  [[ -f $d/endpoint && -f $d/wg0.conf ]] || die "VPN não configurada (citadel vpn-direct <IP> ou citadel relay-provision <IP>)"
  command -v citadel-cli >/dev/null || die "citadel-cli ausente (compile e rode o install)"
  # Caminho A: dentro de casa muitos roteadores não alcançam o próprio IP público (sem hairpin NAT).
  [[ -n $endpoint ]] || endpoint="$(<"$d/endpoint")"
  install -d -m 0700 "$d/peers"
  citadel-cli vpn peer --name "$name" --ip "$ip" --server-pubkey "$(wg pubkey <"$d/wg0.key")" \
    --endpoint "$endpoint" --mtu "$(awk '$1 == "MTU" {print $3; exit}' "$d/wg0.conf")" \
    --out "$d/peers" --append-to "$d/wg0.conf"
  if ip link show wg0 >/dev/null 2>&1; then wg syncconf wg0 <(wg-quick strip wg0); fi
  qrencode -t ansiutf8 <"$d/peers/$name.conf"
}

cmd_vpn_revoke() {
  need_root
  local name="${1:-}" d="$VPN_DIR" tmp
  [[ -n $name ]] || die "uso: citadel vpn-revoke <nome>"
  grep -qxF "# $name" "$d/wg0.conf" || die "não existe peer '$name'"
  tmp="$(mktemp "$d/wg0.conf.XXXXXX")"
  awk -v n="# $name" '$0 == n {skip = 1; next} skip && (/^$/ || /^# /) {skip = 0} !skip' "$d/wg0.conf" >"$tmp"
  chmod 0600 "$tmp"
  mv -f "$tmp" "$d/wg0.conf"
  rm -f "$d/peers/$name.conf"
  if ip link show wg0 >/dev/null 2>&1; then wg syncconf wg0 <(wg-quick strip wg0); fi
  log "peer '$name' revogado (desative também a conta Matrix se for o caso)"
}

# Chave SSH dedicada ao relé. Comentário neutro: nunca usuario@host.
cmd_relay_key() {
  need_root
  local d="$ROOT/vpn/ssh"
  install -d -m 0700 "$ROOT/vpn" "$d"
  [[ -f $d/relay_ed25519 ]] || ssh-keygen -q -t ed25519 -N '' -C citadel-relay -f "$d/relay_ed25519"
  log "cole esta chave pública no campo de chave SSH ao criar a VPS (rótulo neutro, ex.: relay):"
  cat "$d/relay_ed25519.pub"
}

# Só precisa do IP: configura a VPS como relé cego por SSH e liga a VPN aqui.
cmd_relay_provision() {
  need_root
  local ip="${1:-}" user="${2:-root}" d="$ROOT/vpn" out sudo=""
  [[ $ip =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]] || die "uso: citadel relay-provision <IP-da-VPS> [usuario-ssh]"
  [[ -f $d/ssh/relay_ed25519 ]] || die "sem chave SSH — rode 'citadel relay-key' e crie a VPS com ela"
  [[ $user == root ]] || sudo="sudo"
  cmd_vpn_setup >/dev/null # gera as chaves do servidor, se faltarem
  log "configurando $ip como relé cego (via SSH)"
  out="$(ssh -i "$d/ssh/relay_ed25519" -o IdentitiesOnly=yes -o BatchMode=yes \
    -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile="$d/ssh/known_hosts" \
    "$user@$ip" "$sudo bash -s -- $(wg pubkey <"$d/wg-relay.key")" <"$ROOT/vpn-templates/vps/setup-relay.sh")" ||
    die "falha ao configurar a VPS por SSH"
  cmd_vpn_setup "$(tail -n1 <<<"$out")" "$ip"
}

cmd_reset_dev() {
  need_root
  load_env
  [[ $CITADEL_MODE == dev ]] || die "reset-dev só existe no modo dev"
  local ok
  read -r -p "Apaga TODOS os dados e segredos de TESTE em $ROOT. Digite APAGAR: " ok
  [[ $ok == APAGAR ]] || die "cancelado"
  compose down --volumes --remove-orphans
  rm -rf "$ROOT/data" "$ROOT/config" "$ENV_FILE" "$ROOT/dev-credentials.txt"
  log "ambiente de teste zerado"
}

main() {
  local cmd="${1:-}"
  shift || true
  case $cmd in
    install) cmd_install "$@" ;;
    init) cmd_init "$@" ;;
    render) cmd_render ;;
    up) cmd_up ;;
    down) load_env && compose down ;;
    ps) load_env && compose ps ;;
    ready) cmd_ready ;;
    logs) load_env && compose logs --tail=200 "$@" ;;
    admin) cmd_admin "$@" ;;
    demo) cmd_demo "$@" ;;
    doctor) cmd_doctor ;;
    smoke) cmd_smoke ;;
    backup) cmd_backup ;;
    vpn-setup) cmd_vpn_setup "$@" ;;
    vpn-direct) cmd_vpn_direct "$@" ;;
    vpn-peer) cmd_vpn_peer "$@" ;;
    vpn-revoke) cmd_vpn_revoke "$@" ;;
    relay-key) cmd_relay_key ;;
    relay-provision) cmd_relay_provision "$@" ;;
    reset-dev) cmd_reset_dev ;;
    *) awk 'NR == 1 { next } /^#/ { sub(/^# ?/, ""); print; next } { exit }' "${BASH_SOURCE[0]}"; exit 1 ;;
  esac
}

main "$@"
