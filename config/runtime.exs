import Config

if config_env() == :prod do
  host = System.get_env("PHX_HOST") || System.fetch_env!("RENDER_EXTERNAL_HOSTNAME")
  port = System.get_env("PORT", "4000") |> String.to_integer()

  config :paperknight, PaperknightWeb.Endpoint,
    server: true,
    url: [scheme: "https", host: host, port: 443],
    http: [ip: {0, 0, 0, 0}, port: port],
    secret_key_base: System.fetch_env!("SECRET_KEY_BASE")
end
