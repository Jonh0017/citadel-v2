#!/bin/sh
# Marca Citadel sobre o Cinny (roda no build da imagem; BusyBox sh/sed).
# Falha se um trecho esperado sumir: uma versão nova do Cinny que mude o HTML/JS
# deve quebrar o build, e não subir pela metade.
set -eu
cd /usr/share/nginx/html

need() {
  grep -q -- "$1" "$2" || { echo "patch: '$1' não encontrado em $2" >&2; exit 1; }
}

# Nome, metadados e ícones (os metadados og:* apontavam para cinny.in). O manifest.json
# (app instalado no PC/celular) e os PNGs vêm prontos do Dockerfile.
need '<title>Cinny</title>' index.html
need 'id="favicon"' index.html
sed -i \
  -e 's#<title>Cinny</title>#<title>Citadel</title>#' \
  -e 's#content="Cinny"#content="Citadel"#g' \
  -e '/og:url/d' -e '/og:image/d' \
  -e 's#<link id="favicon" rel="shortcut icon" href="[^"]*" />#<link id="favicon" rel="icon" type="image/svg+xml" href="/assets/citadel-logo.svg" /><link rel="apple-touch-icon" href="/assets/citadel-apple-touch.png" />#' \
  index.html
need 'citadel-logo.svg' index.html
need 'apple-touch-icon' index.html
need '"purpose": "maskable"' manifest.json

# Textos visíveis e o nome de sessão que os outros membros veem ("Cinny Web" -> "Citadel Web").
# Logo embutido (login, boas-vindas, "sobre", aba e notificações) e as versões com bolinha
# de não lidas: os nomes M0/Iqe/Tqe são do build fixado por digest; o need() pega mudança.
# Temas: só Claro e Escuro (o Cinny traz também Silver e Butter).
# Padrões do Brasil: relógio de 24 h e data dd/mm/aaaa (cada um ainda pode mudar em Settings).
found=0
for f in assets/index-*.js; do
  grep -q 'children:"Cinny"' "$f" || continue
  found=1
  need '[,; ]M0="data:image/svg+xml,' "$f"
  need '[,; ]Iqe="data:image/svg+xml,' "$f"
  need '[,; ]Tqe="data:image/svg+xml,' "$f"
  need 'useMemo(()=>\[oF,L\$,_3,N\$\],\[\])' "$f"
  need 'hour24Clock:!1,dateFormatString:"D MMM YYYY"' "$f"
  sed -i \
    -e 's/children:"Cinny"/children:"Citadel"/g' \
    -e 's/Welcome to Cinny/Welcome to Citadel/g' \
    -e 's/initial_device_display_name:"Cinny Web"/initial_device_display_name:"Citadel Web"/g' \
    -e 's/alt:"Cinny [Ll]ogo"/alt:"Citadel"/g' \
    -e 's#\([,; ]\)M0="data:image/svg+xml,[^"]*"#\1M0="/assets/citadel-logo.svg"#' \
    -e 's#\([,; ]\)Iqe="data:image/svg+xml,[^"]*"#\1Iqe="/assets/citadel-unread.svg"#' \
    -e 's#\([,; ]\)Tqe="data:image/svg+xml,[^"]*"#\1Tqe="/assets/citadel-highlight.svg"#' \
    -e 's/useMemo(()=>\[oF,L\$,_3,N\$\],\[\])/useMemo(()=>[oF,_3],[])/' \
    -e 's#hour24Clock:!1,dateFormatString:"D MMM YYYY"#hour24Clock:!0,dateFormatString:"DD/MM/YYYY"#' \
    "$f"
  need 'M0="/assets/citadel-logo.svg"' "$f"
  need 'useMemo(()=>\[oF,_3\],\[\])' "$f"
  need 'hour24Clock:!0,dateFormatString:"DD/MM/YYYY"' "$f"
done
[ "$found" = 1 ] || { echo "patch: bundle principal do Cinny não encontrado" >&2; exit 1; }

rm -f netlify.toml sw.js.map
printf 'server_tokens off;\n' >/etc/nginx/conf.d/00-citadel.conf
# Arquivo estático para ~20 pessoas: um processo nginx basta (o padrão é um por núcleo do PC).
need 'worker_processes  auto;' /etc/nginx/nginx.conf
sed -i 's/^worker_processes  auto;/worker_processes 1;/' /etc/nginx/nginx.conf

# AGPL-3.0 §13: quem usa pela rede tem direito ao código-fonte, inclusive das modificações.
# Fica em /assets: fora de /assets e /public o nginx do Cinny responde com o index.html.
cat >assets/citadel-source.txt <<'EOF'
Citadel usa o Cinny (https://github.com/cinnyapp/cinny), licença AGPL-3.0, com estas modificações:
- nome "Citadel" no título, metadados, ícones, logo e textos de marca;
- temas reduzidos a Claro (Light) e Escuro (Dark);
- relógio de 24 h e data dd/mm/aaaa como padrão;
- nome de sessão padrão "Citadel Web".
O script exato das modificações está disponível com o administrador do Citadel.
EOF
chmod 0644 assets/citadel-source.txt
