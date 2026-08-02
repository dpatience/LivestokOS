# ── Build stage ──────────────────────────────────────────────────────────────
FROM elixir:1.18-otp-27-slim AS builder

RUN apt-get update -y && \
    apt-get install -y --no-install-recommends build-essential git ca-certificates && \
    apt-get clean && rm -rf /var/lib/apt/lists/*

ENV MIX_ENV=prod
WORKDIR /app

RUN mix local.hex --force && mix local.rebar --force

# Dependency layer — cache deps compilation across code-only changes
COPY mix.exs mix.lock ./
COPY apps/livestok_os_core/mix.exs apps/livestok_os_core/
COPY apps/livestok_os_ingest/mix.exs apps/livestok_os_ingest/
COPY apps/livestok_os_twin/mix.exs apps/livestok_os_twin/
COPY apps/livestok_os_ops/mix.exs apps/livestok_os_ops/
COPY apps/livestok_os_satellite/mix.exs apps/livestok_os_satellite/
COPY apps/livestok_os_ai/mix.exs apps/livestok_os_ai/
COPY apps/livestok_os_web/mix.exs apps/livestok_os_web/
COPY config/config.exs config/prod.exs config/
RUN mix deps.get --only prod && mix deps.compile

# Application code
COPY apps apps
COPY config/runtime.exs config/
COPY rel rel
RUN mix compile --warnings-as-errors && mix release livestok_os

# ── Runtime stage ────────────────────────────────────────────────────────────
FROM debian:bookworm-slim AS runner

RUN apt-get update -y && \
    apt-get install -y --no-install-recommends libstdc++6 openssl libncursesw6 locales ca-certificates && \
    apt-get clean && rm -rf /var/lib/apt/lists/* && \
    sed -i '/en_US.UTF-8/s/^# //g' /etc/locale.gen && locale-gen

ENV LANG=en_US.UTF-8 LANGUAGE=en_US:en LC_ALL=en_US.UTF-8

WORKDIR /app
RUN useradd --create-home app && chown -R app /app
USER app

COPY --from=builder --chown=app:app /app/_build/prod/rel/livestok_os ./

ENV PHX_SERVER=true
EXPOSE 4000

# `server` (rel/overlays/bin) migrates then starts the node.
CMD ["/app/bin/server"]
