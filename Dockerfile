# ─────────────────────────────────────────────────────────────────────────────
# Stage 1 — Builder
# ─────────────────────────────────────────────────────────────────────────────
ARG RUST_VERSION=1.95
FROM rust:${RUST_VERSION}-alpine AS builder

RUN apk add --no-cache \
        musl-dev \
        pkgconfig \
        openssl-dev \
        openssl-libs-static

# TARGETARCH is injected by Docker (e.g. amd64, arm64).
# We map it to the Rust MUSL triple and store it in an ARG so it can be
# used in both RUN instructions AND the COPY instruction in stage 2.
ARG TARGETARCH
RUN case "$TARGETARCH" in \
      amd64) echo "x86_64-unknown-linux-musl"      > /target ;; \
      arm64) echo "aarch64-unknown-linux-musl"     > /target ;; \
      arm)   echo "armv7-unknown-linux-musleabihf" > /target ;; \
      *)     echo "Unsupported arch: $TARGETARCH" >&2; exit 1 ;; \
    esac

# Read the file into an ARG so Docker can expand it in COPY --from later.
# ARG values ARE expanded in COPY instructions; shell $(...) is NOT.
ARG RUST_TARGET
RUN RUST_TARGET=$(cat /target) && echo "RUST_TARGET=$RUST_TARGET"
RUN rustup target add "$(cat /target)"

WORKDIR /app

COPY Cargo.toml Cargo.lock* ./
RUN mkdir src && echo 'fn main(){}' > src/main.rs

ENV RUSTFLAGS="-C target-feature=+crt-static"
RUN cargo build --release --target "$(cat /target)" 2>/dev/null || true

COPY src        ./src
COPY migrations ./migrations
COPY .sqlx      ./.sqlx
ENV  SQLX_OFFLINE=true

RUN touch src/main.rs
RUN cargo build --release --target "$(cat /target)"

# Write the triple into a file we can read back as ARG in stage 2
RUN cp /target /app/rust_target

# ─────────────────────────────────────────────────────────────────────────────
# Stage 2 — Runtime
# ─────────────────────────────────────────────────────────────────────────────
FROM alpine:3.20 AS runtime

RUN apk add --no-cache ca-certificates
RUN addgroup -S vault && adduser -S vault -G vault

WORKDIR /app

# Re-declare TARGETARCH in this stage (ARGs don't cross stage boundaries).
# Use the same case statement to resolve the triple — this is the only
# reliable way to get shell-computed values into a COPY instruction.
ARG TARGETARCH
RUN case "$TARGETARCH" in \
      amd64) echo "x86_64-unknown-linux-musl"      > /target ;; \
      arm64) echo "aarch64-unknown-linux-musl"     > /target ;; \
      arm)   echo "armv7-unknown-linux-musleabihf" > /target ;; \
      *)     echo "Unsupported arch: $TARGETARCH" >&2; exit 1 ;; \
    esac

# Copy the binary using a RUN+cp trick since COPY cannot expand shell expressions.
# We COPY the whole target release dir from builder, then keep only the binary.
COPY --from=builder /app/target /app/target
COPY --from=builder /app/migrations ./migrations

RUN cp /app/target/$(cat /target)/release/command-vault-api ./command-vault-api \
 && rm -rf /app/target \
 && chown -R vault:vault /app

USER vault

ENV DATABASE_URL=postgres://db_user:vault_passwd@postgres:5432/vault_db

EXPOSE 3000

ENTRYPOINT ["./command-vault-api"]
