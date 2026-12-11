defmodule PaperknightWeb.BattleLiveTest do
  use ExUnit.Case, async: true
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias Paperknight.Rooms

  @endpoint PaperknightWeb.Endpoint

  test "the lobby creates a room, accepts one guest, and keeps browser identities across refreshes" do
    {host_conn, path, code} = create_room()
    {:ok, host, html} = live(recycle(host_conn), path)
    assert html =~ "Waiting for Player 2 to join"
    assert html =~ "/art/knight-idle.png"
    assert has_element?(host, ~s(#room-code[value="#{code}"]))
    assert has_element?(host, ~s(button[phx-value-action="right"][disabled]))

    assert html_response(enter("Guest", "join", "INVALID"), 200) =~ "Room not found"
    assert {:error, {:redirect, %{to: "/"}}} = live(build_conn(), path)

    guest_conn = enter("Guest", "join", String.downcase(code))
    assert redirected_to(guest_conn) == path
    {:ok, guest, html} = live(recycle(guest_conn), path)
    assert html =~ "Controlling Guest"
    assert eventually(fn -> render(host) =~ "Controlling Host" end)
    assert html_response(enter("Third", "join", code), 200) =~ "already has two players"

    GenServer.stop(guest.pid)
    assert eventually(fn -> render(host) =~ "other player disconnected" end)
    {:ok, refreshed, html} = live(recycle(guest_conn), path)
    assert html =~ "You are Player 2"
    assert has_element?(refreshed, "#fighter-2.controlled")
    assert eventually(fn -> !String.contains?(render(host), "other player disconnected") end)
  end

  test "teammates can move concurrently, the turn waits for animations, and only the host acts for the enemy" do
    {host, guest, code} = ready_room()
    {isolated_conn, isolated_path, _} = create_room()
    {:ok, isolated, _} = live(recycle(isolated_conn), isolated_path)

    assert {:error, :not_your_turn} = Rooms.call(code, {:act, "outsider", 1, {:pass, :both}})
    assert click(host, "attack1") =~ "out of range"
    click(host, "right")
    click(guest, "right")

    for view <- [host, guest] do
      assert eventually(fn ->
               has_element?(view, ~s(#fighter-1[data-state="moving"][data-position="2"])) &&
                 has_element?(view, ~s(#fighter-2[data-state="moving"][data-position="3"]))
             end)

      assert render(view) =~ "Heroes&#39; turn"
    end

    for view <- [host, guest] do
      assert eventually(fn ->
               has_element?(view, ~s|button[phx-value-action="both"]:not([disabled])|)
             end)
    end

    click(host, "both")
    click(guest, "both")

    for view <- [host, guest] do
      assert eventually(fn -> render(view) =~ "Enemies&#39; turn" end)
    end

    assert has_element?(host, "#fighter-3.controlled")
    assert has_element?(guest, ~s(button[phx-value-action="right"][disabled]))
    assert render(guest) =~ "Waiting for the host"
    click(host, "left")
    assert eventually(fn -> has_element?(guest, ~s(#fighter-3[data-position="7"])) end)
    assert render(isolated) =~ "Waiting for Player 2"
    assert has_element?(isolated, ~s(#fighter-3[data-position="8"]))
  end

  test "the server checks both seat ownership and host-only restart" do
    assert {:ok, code} = Rooms.create("host", "Host")
    assert :ok = Rooms.call(code, {:join, "guest", "Guest"})

    assert {:error, :not_your_turn} = Rooms.call(code, {:act, "guest", 1, {:pass, :both}})
    assert {:error, :not_your_turn} = Rooms.call(code, {:act, "host", 2, {:pass, :both}})
    assert {:error, :unavailable} = Rooms.call(code, {:pass, 1, :both})
    assert :ok = Rooms.call(code, {:act, "host", 1, {:pass, :both}})
    assert :ok = Rooms.call(code, {:act, "guest", 2, {:pass, :both}})
    assert {:error, :not_your_turn} = Rooms.call(code, {:act, "guest", 3, {:pass, :both}})
    assert {:error, :unavailable} = Rooms.call(code, {:restart, "host"})
    assert :ok = Rooms.call(code, {:act, "host", 3, {:pass, :both}})
    assert {:ok, 2, %{current_team: :heroes}} = Rooms.call(code, {:view, "guest", false})
  end

  test "both browsers see attack damage and victory, and the host resets the same room" do
    {host, guest, code} = ready_room()

    set_battle(code, fn state ->
      state
      |> put_in([:characters, 1, Access.key!(:position)], 7)
      |> put_in([:characters, 3, Access.key!(:health)], 25)
    end)

    click(host, "attack1")

    for view <- [host, guest] do
      assert eventually(fn -> has_element?(view, ~s(#fighter-1[data-state="attacking"])) end)
      assert has_element?(view, ~s(#fighter-3[data-state="defeated"]))
    end

    for view <- [host, guest] do
      assert eventually(fn -> has_element?(view, ".result h2", "Victory") end)
    end

    refute has_element?(guest, ~s(button[phx-click="restart"]))
    render_click(guest, "restart", %{})
    assert has_element?(guest, ".result h2", "Victory")
    host |> element(~s(button[phx-click="restart"])) |> render_click()

    for view <- [host, guest] do
      assert eventually(fn -> has_element?(view, ~s(#fighter-1[data-position="0"])) end)
      assert has_element?(view, ~s(#fighter-2[data-position="1"]))
      assert has_element?(view, ~s(#fighter-3[data-position="8"]))
      refute has_element?(view, ".result")
    end
  end

  test "both browsers see enemy stun, recovery and defeat" do
    {host, guest, code} = ready_room()

    set_battle(code, fn state ->
      state
      |> put_in([:characters, 2, Access.key!(:position)], 7)
      |> put_in([:characters, 1, Access.key!(:state)], :defeated)
      |> put_in([:characters, 1, Access.key!(:health)], 0)
      |> put_in([:characters, 2, Access.key!(:health)], 40)
    end)

    click(guest, "both")
    assert eventually(fn -> has_element?(host, "#fighter-3.controlled") end)
    click(host, "attack1")

    for view <- [host, guest] do
      assert eventually(fn -> has_element?(view, ~s(#fighter-2[data-state="stunned"])) end)
      assert render(view) =~ "10 / 100 HP"
    end

    assert eventually(fn -> has_element?(guest, ~s(#fighter-2[data-state="idle"])) end)
    click(host, "both")
    assert eventually(fn -> has_element?(guest, "#fighter-2.controlled") end)
    click(guest, "both")
    assert eventually(fn -> has_element?(host, "#fighter-3.controlled") end)
    click(host, "attack1")

    for view <- [host, guest] do
      assert eventually(fn -> has_element?(view, ".result h2", "Defeat") end)
    end
  end

  defp enter(name, mode, code) do
    conn = get(build_conn(), "/")
    [_, token] = Regex.run(~r/name="_csrf_token" value="([^"]+)"/, html_response(conn, 200))

    body =
      URI.encode_query(%{"name" => name, "mode" => mode, "code" => code, "_csrf_token" => token})

    conn
    |> recycle()
    |> Plug.Conn.put_req_header("content-type", "application/x-www-form-urlencoded")
    |> post("/rooms", body)
  end

  defp create_room do
    conn = enter("Host", "create", "")
    path = redirected_to(conn)
    {conn, path, Path.basename(path)}
  end

  defp ready_room do
    {host_conn, path, code} = create_room()
    guest_conn = enter("Guest", "join", code)
    {:ok, host, _} = live(recycle(host_conn), path)
    {:ok, guest, _} = live(recycle(guest_conn), path)
    {host, guest, code}
  end

  defp set_battle(code, update), do: :sys.replace_state(Rooms.via(code), update)

  defp click(view, action) do
    view |> element(~s(button[phx-value-action="#{action}"])) |> render_click()
  end

  defp eventually(check, tries \\ 100)
  defp eventually(check, 0), do: check.()

  defp eventually(check, tries) do
    if check.() do
      true
    else
      Process.sleep(20)
      eventually(check, tries - 1)
    end
  end
end
