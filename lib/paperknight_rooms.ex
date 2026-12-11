defmodule Paperknight.Rooms do
  def create(player, name) do
    code = Base.encode32(:crypto.strong_rand_bytes(4), padding: false)

    case DynamicSupervisor.start_child(Paperknight.Battles, {Battle, {:room, code, player, name}}) do
      {:ok, _pid} -> {:ok, code}
      {:error, {:already_started, _pid}} -> create(player, name)
      {:error, _reason} -> {:error, :unavailable}
    end
  end

  def via(code), do: {:via, Registry, {Paperknight.RoomRegistry, code}}
  def topic(code), do: "room:" <> code
  def normalize(code), do: code |> String.trim() |> String.upcase()

  def call(code, request) do
    GenServer.call(via(code), request)
  catch
    :exit, {:noproc, _} -> {:error, :missing}
    :exit, {:normal, _} -> {:error, :missing}
  end

  def roster(names) do
    fighters = [{1, :knight, names[1], 0, :heroes}, {3, :stapler, "Red Stapler", 8, :enemies}]
    fighters = if names[2], do: [{2, :knight, names[2], 1, :heroes} | fighters], else: fighters

    Map.new(fighters, fn {id, type, name, position, team} ->
      {:ok, character} = CharacterFactory.create(type, name, position, team, id)
      {id, character}
    end)
  end

  def controller(%{current_team: :heroes}, seat), do: seat
  def controller(%{current_team: :enemies}, 1), do: 3
  def controller(_state, _seat), do: nil
end
