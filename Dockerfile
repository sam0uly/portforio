FROM node:22-bookworm-slim AS frontend

COPY --from=oven/bun:1-debian /usr/local/bin/bun /usr/local/bin/bun

RUN apt-get update \
  && apt-get install -y --no-install-recommends ca-certificates chromium \
  && rm -rf /var/lib/apt/lists/* \
  && npm install -g elm@0.19.3-0

ENV CHROME_PATH=/usr/bin/chromium

WORKDIR /app

COPY package.json bun.lock elm.json ./
RUN bun install --frozen-lockfile

COPY index.html vite.config.ts tsconfig.json ./
COPY src ./src
COPY public ./public
COPY content ./content
COPY scripts ./scripts

RUN bun run build

FROM golang:1.27-alpine AS backend

RUN apk add --no-cache ca-certificates

WORKDIR /app

COPY go.mod ./
COPY server ./server

RUN CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -trimpath -ldflags="-s -w" -o /out/server ./server

FROM scratch

COPY --from=backend /etc/ssl/certs/ca-certificates.crt /etc/ssl/certs/ca-certificates.crt
COPY --from=backend /out/server /server
COPY --from=frontend /app/dist /dist

ENV PORT=8080
ENV DIST_DIR=/dist

EXPOSE 8080

ENTRYPOINT ["/server"]
