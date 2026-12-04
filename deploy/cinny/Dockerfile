# Interface principal: Cinny (cliente Matrix com layout estilo Discord) com a marca Citadel.
# O código do Cinny fica intacto; patch.sh só troca marca/textos. Versão e digest fixos no compose.yaml.
ARG CINNY_VERSION=v4.12.8
ARG CINNY_DIGEST

FROM ghcr.io/cinnyapp/cinny:${CINNY_VERSION}@${CINNY_DIGEST}
# --chmod: o install deixa os arquivos 0640 (root) e o nginx lê como usuário nginx (sem isso: 403).
# Só /assets e /public são servidos como arquivo; o resto o nginx do Cinny reescreve para o index.html.
COPY --chmod=0644 citadel-logo.svg icons/citadel-unread.svg icons/citadel-highlight.svg \
  icons/citadel-maskable-192.png icons/citadel-maskable-512.png icons/citadel-apple-touch.png \
  /usr/share/nginx/html/assets/
COPY --chmod=0644 icons/android/ /usr/share/nginx/html/public/android/
COPY --chmod=0644 manifest.json /usr/share/nginx/html/manifest.json
COPY patch.sh /tmp/patch.sh
RUN sh /tmp/patch.sh && rm /tmp/patch.sh
