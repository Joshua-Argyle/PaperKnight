defmodule PaperknightWeb.Layout do
  use Phoenix.Component

  def root(assigns) do
    ~H"""
    <!DOCTYPE html>
    <html lang="en">
      <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width, initial-scale=1" />
        <meta name="csrf-token" content={Plug.CSRFProtection.get_csrf_token()} />
        <title>PaperKnight</title>
        <link rel="stylesheet" href={PaperknightWeb.Endpoint.static_path("/assets/battle.css")} />
        <link :for={path <- PaperknightWeb.Sprites.paths()} rel="preload" as="image" href={path} />
        <script defer src="/vendor/phoenix/phoenix.min.js">
        </script>
        <script defer src="/vendor/live/phoenix_live_view.min.js">
        </script>
        <script defer src={PaperknightWeb.Endpoint.static_path("/assets/battle.js")}>
        </script>
      </head>
      <body>{@inner_content}</body>
    </html>
    """
  end
end

defmodule PaperknightWeb.Router do
  use Phoenix.Router
  import Phoenix.LiveView.Router

  pipeline :browser do
    plug(:accepts, ["html"])
    plug(:fetch_session)
    plug(:ensure_player)
    plug(:protect_from_forgery)
    plug(:put_secure_browser_headers)
    plug(:put_root_layout, html: {PaperknightWeb.Layout, :root})
    plug(:fetch_live_flash)
  end

  get("/health", PaperknightWeb.LobbyController, :health)

  scope "/" do
    pipe_through(:browser)
    get("/", PaperknightWeb.LobbyController, :index)
    post("/rooms", PaperknightWeb.LobbyController, :enter)
    live("/rooms/:code", PaperknightWeb.BattleLive)
  end

  defp ensure_player(conn, opts), do: PaperknightWeb.LobbyController.identity(conn, opts)
end

defmodule PaperknightWeb.ErrorHTML do
  def render(template, _assigns), do: Phoenix.Controller.status_message_from_template(template)
end

defmodule PaperknightWeb.Endpoint do
  use Phoenix.Endpoint, otp_app: :paperknight

  @session [
    store: :cookie,
    key: "_paperknight",
    signing_salt: "deskSession",
    same_site: "Lax",
    secure: Mix.env() == :prod
  ]
  socket("/live", Phoenix.LiveView.Socket, websocket: [connect_info: [session: @session]])

  plug(Plug.Static, at: "/", from: :paperknight, only: ~w(art assets))

  plug(Plug.Static,
    at: "/vendor/phoenix",
    from: {:phoenix, "priv/static"},
    only: ~w(phoenix.min.js)
  )

  plug(Plug.Static,
    at: "/vendor/live",
    from: {:phoenix_live_view, "priv/static"},
    only: ~w(phoenix_live_view.min.js)
  )

  plug(Plug.RequestId)
  plug(Plug.Head)
  plug(Plug.Parsers, parsers: [:urlencoded])
  plug(Plug.Session, @session)
  plug(PaperknightWeb.Router)
end
