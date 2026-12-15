FROM node:22-alpine AS build

WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci

COPY . .
RUN npm run build

FROM nginx:1.27-alpine

# The nginx image runs envsubst over *.template files at container start.
# docker-compose keeps the default; a PaaS can point this at its private API
# address, e.g. API_UPSTREAM=lipatrack-api:8000, and may set PORT.
ENV API_UPSTREAM=backend:8000
ENV PORT=80
COPY default.conf.template /etc/nginx/templates/default.conf.template
COPY --from=build /app/dist /usr/share/nginx/html

EXPOSE 80

HEALTHCHECK --interval=30s --timeout=5s --start-period=5s --retries=3 \
  CMD wget -qO- "http://127.0.0.1:${PORT:-80}/" >/dev/null || exit 1
