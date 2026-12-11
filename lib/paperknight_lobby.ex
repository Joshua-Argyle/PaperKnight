defmodule PaperknightWeb.LobbyController do
  use Phoenix.Controller, formats: [:html]
  import Phoenix.Component
  alias Paperknight.Rooms

  def index(conn, _params), do: page(conn, Phoenix.Flash.get(conn.assigns.flash, :error))
  def health(conn, _params), do: text(conn, "ok")

  def identity(conn, _opts) do
    case get_session(conn, :player) do
      nil -> put_session(conn, :player, Base.url_encode64(:crypto.strong_rand_bytes(32)))
      _ -> conn
    end
  end

  def enter(conn, params) do
    player = get_session(conn, :player)
    name = if is_binary(params["name"]), do: String.trim(params["name"]), else: ""
    code = if is_binary(params["code"]), do: Rooms.normalize(params["code"]), else: ""

    result =
      cond do
        String.length(name) not in 1..32 ->
          {:error, :name}

        params["mode"] == "create" ->
          Rooms.create(player, name)

        params["mode"] == "join" ->
          with :ok <- Rooms.call(code, {:join, player, name}), do: {:ok, code}

        true ->
          {:error, :unavailable}
      end

    case result do
      {:ok, code} -> redirect(conn, to: "/rooms/" <> code)
      {:error, :name} -> page(conn, "Enter a player name between 1 and 32 characters.")
      {:error, :missing} -> page(conn, "Room not found. Check the room code and try again.")
      {:error, :full} -> page(conn, "This room already has two players.")
      {:error, _} -> page(conn, "The battle is unavailable. Try again.")
    end
  end

  defp page(conn, error) do
    content = lobby(%{error: error})

    html(
      conn,
      PaperknightWeb.Layout.root(%{inner_content: content}) |> Phoenix.HTML.Safe.to_iodata()
    )
  end

  defp lobby(assigns) do
    ~H"""
    <main class="lobby">
      <h1>PaperKnight</h1>
      <p>Team up with another Paper Knight against the Red Stapler.</p>
      <form method="post" action="/rooms">
        <input type="hidden" name="_csrf_token" value={Plug.CSRFProtection.get_csrf_token()} />
        <label for="player-name">Player name</label>
        <input id="player-name" name="name" required maxlength="32" autocomplete="nickname" />
        <button name="mode" value="create">Create battle</button>
        <label for="join-code">Room code</label>
        <input id="join-code" name="code" maxlength="7" autocapitalize="characters" />
        <button name="mode" value="join">Join battle</button>
      </form>
      <p :if={@error} role="alert">{@error}</p>
    </main>
    """
  end
end
