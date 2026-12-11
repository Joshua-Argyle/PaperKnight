import Config

config :phoenix, :json_library, Jason

config :paperknight, PaperknightWeb.Endpoint,
  adapter: Bandit.PhoenixAdapter,
  url: [host: "localhost"],
  http: [ip: {127, 0, 0, 1}, port: 4000],
  pubsub_server: Paperknight.PubSub,
  live_view: [signing_salt: "deskBattle"],
  render_errors: [formats: [html: PaperknightWeb.ErrorHTML], layout: false]

if config_env() == :prod do
  config :logger, level: :info

  config :paperknight, PaperknightWeb.Endpoint,
    cache_static_manifest: "priv/static/cache_manifest.json"
else
  config :paperknight, PaperknightWeb.Endpoint,
    secret_key_base: "paperknight-local-development-only-desk-battle-local-development-only"
end
