# Image de production du backend (spec 028) : binaire seul, utilisateur non root, aucun outil superflu.
# Construction : docker build -t shreddish-api backend/
FROM rust:1.98-slim-trixie AS build
WORKDIR /src
# Tâches de compilation (VPS partagé, sans swap : --build-arg BUILD_JOBS=2) ; vide : tous les cœurs.
ARG BUILD_JOBS=
COPY Cargo.toml Cargo.lock ./
COPY src src
COPY prompts prompts
COPY static static
COPY templates templates
RUN --mount=type=cache,target=/usr/local/cargo/registry \
    --mount=type=cache,target=/src/target \
    cargo build --release --locked ${BUILD_JOBS:+-j $BUILD_JOBS} && cp target/release/shreddish-api /shreddish-api

FROM debian:trixie-slim
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates tzdata \
    && rm -rf /var/lib/apt/lists/* \
    && useradd --system --uid 10001 --no-create-home --shell /usr/sbin/nologin shreddish
COPY --from=build /shreddish-api /usr/local/bin/shreddish-api
USER 10001
ENV BIND_ADDR=0.0.0.0:8080 \
    RUST_LOG=shreddish_api=info,tower_http=info
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
    CMD ["shreddish-api", "healthcheck"]
ENTRYPOINT ["shreddish-api"]
