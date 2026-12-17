# Denoback-Server (PocketBase) – gebaut von Coolify direkt aus diesem Ordner.
FROM alpine:3.20

ARG PB_VERSION=0.40.6
# Wird von BuildKit gesetzt (amd64 oder arm64).
ARG TARGETARCH=amd64

RUN apk add --no-cache unzip ca-certificates wget \
 && wget -q -O /tmp/pb.zip \
    "https://github.com/pocketbase/pocketbase/releases/download/v${PB_VERSION}/pocketbase_${PB_VERSION}_linux_${TARGETARCH}.zip" \
 && unzip /tmp/pb.zip pocketbase -d /pb/ \
 && rm /tmp/pb.zip

COPY pb_migrations /pb/pb_migrations
COPY pb_hooks /pb/pb_hooks

# Hier liegen Datenbank und hochgeladene Dateien: in Coolify als dauerhaften Speicher einhängen.
VOLUME /pb/pb_data
EXPOSE 8090

CMD ["/pb/pocketbase", "serve", "--http=0.0.0.0:8090", "--dir=/pb/pb_data", \
     "--migrationsDir=/pb/pb_migrations", "--hooksDir=/pb/pb_hooks"]
