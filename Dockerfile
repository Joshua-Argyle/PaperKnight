FROM hexpm/elixir:1.20.5-erlang-29.2-debian-bookworm-20261123-slim AS build

WORKDIR /app
ENV MIX_ENV=prod

RUN apt-get update && apt-get install -y --no-install-recommends build-essential ca-certificates git \
    && rm -rf /var/lib/apt/lists/*
RUN mix local.hex --force && mix local.rebar --force

COPY mix.exs mix.lock ./
COPY config/config.exs config/
RUN mix deps.get --only prod && mix deps.compile

COPY lib lib
COPY priv priv
COPY config/runtime.exs config/
RUN mix compile --warnings-as-errors && mix phx.digest && mix release

FROM debian:bookworm-slim

RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates libncurses6 libssl3 libstdc++6 \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY --from=build /app/_build/prod/rel/paperknight ./
USER 65534:65534
ENV PORT=10000 RELEASE_TMP=/tmp/paperknight
EXPOSE 10000
CMD ["bin/paperknight", "start"]
