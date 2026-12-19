# ---------- Build stage ----------
FROM node:24-alpine3.23 AS build

WORKDIR /app

# Copia apenas manifests para aproveitar cache
COPY package.json yarn.lock ./
RUN yarn install --frozen-lockfile

# Copia o restante do código
COPY . .

# Não publica source maps (.map) com o código-fonte
ENV GENERATE_SOURCEMAP=false

# Variáveis REACT_APP_* embutidas no build (vindas de ARG_* no CI)
ARG REACT_APP_LOGIN_UNICO
ARG REACT_APP_CLIENT_ID
ARG REACT_APP_REDIRECT_URI
ARG REACT_APP_LOGOUT_URI
ARG REACT_APP_API_URL
ARG REACT_APP_API_REDIRECT_URI

# Ambiente LAVID: troca o player Unity pelo build com a API LAVID (commit d9f2dac1).
# Só ativo com ARG_UNITY_BUILD=lavid no CI; demais ambientes mantêm public/unity.
ARG UNITY_BUILD
RUN if [ "$UNITY_BUILD" = "lavid" ]; then cp unity-lavid/* public/unity/; fi
RUN yarn build

# ---------- Runtime stage ----------
FROM nginx:mainline-alpine-perl

# Atualiza pacotes do SO para corrigir CVEs de sistema no runtime
RUN apk update && apk upgrade --no-cache \
    && apk add --no-cache "busybox>=1.37.0-r35" "busybox-binsh>=1.37.0-r35" "ssl_client>=1.37.0-r35"

# Copia sua configuração
COPY nginx.conf /etc/nginx/conf.d/default.conf

# Copia build
COPY --from=build /app/build /usr/share/nginx/html

# Copia script de geração de config
COPY gen-config.sh /usr/local/bin/gen-config.sh
RUN chmod +x /usr/local/bin/gen-config.sh

ENV CONFIG_PATH=/usr/share/nginx/html/config.js

RUN apk add --no-cache libcap-setcap \
    && setcap cap_net_bind_service=+ep /usr/sbin/nginx \
    && apk del --no-cache libcap-setcap \
    && touch /run/nginx.pid "$CONFIG_PATH" \
    && chown -R nginx:nginx /var/cache/nginx /run/nginx.pid "$CONFIG_PATH"

USER nginx

EXPOSE 80

ENTRYPOINT ["gen-config.sh"]
CMD ["nginx", "-g", "daemon off;"]
