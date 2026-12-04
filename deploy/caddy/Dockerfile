# Caddy com o plugin de DNS da deSEC (desafio DNS-01 do Let's Encrypt).
# Versões e digests fixos; passados pelo compose.yaml.
ARG CADDY_VERSION=2.11.7
ARG CADDY_BUILDER_DIGEST
ARG CADDY_RUNTIME_DIGEST

FROM docker.io/library/caddy:${CADDY_VERSION}-builder-alpine@${CADDY_BUILDER_DIGEST} AS builder
ARG CADDY_DNS_DESEC_VERSION=v1.1.0
RUN xcaddy build --with github.com/caddy-dns/desec@${CADDY_DNS_DESEC_VERSION}

FROM docker.io/library/caddy:${CADDY_VERSION}-alpine@${CADDY_RUNTIME_DIGEST}
COPY --from=builder /usr/bin/caddy /usr/bin/caddy
