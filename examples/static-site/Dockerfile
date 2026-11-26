FROM caddy:2-alpine
RUN setcap -r /usr/bin/caddy
COPY --chmod=644 index.html /srv/index.html
COPY --chmod=644 Caddyfile /etc/caddy/Caddyfile
ENV XDG_DATA_HOME=/tmp XDG_CONFIG_HOME=/tmp
USER 10001:10001
