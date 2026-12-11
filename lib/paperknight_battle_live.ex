defmodule PaperknightWeb.BattleLive do
  use Phoenix.LiveView

  alias Paperknight.Rooms
  alias PaperknightWeb.Sprites

  @commands %{
    "left" => {:move, :left},
    "right" => {:move, :right},
    "attack1" => {:attack, 1},
    "attack2" => {:attack, 2},
    "tactical" => {:pass, :tactical},
    "offensive" => {:pass, :offensive},
    "both" => {:pass, :both}
  }

  @errors %{
    out_of_bounds: "You've reached the edge of the desk.",
    position_occupied: "That position is occupied.",
    out_of_range: "That target is out of range.",
    character_busy: "Wait for the current action to finish.",
    moving: "Wait for the move to finish.",
    attacking: "Wait for the attack to finish.",
    stunned: "This fighter is recovering from a hit.",
    already_consumed: "That action has already been used.",
    not_your_turn: "The other team is taking its turn.",
    battle_over: "The battle has ended."
  }

  @impl true
  def mount(%{"code" => code} = params, session, socket) do
    player = session["player"]
    code = Rooms.normalize(code)

    if connected?(socket) do
      Phoenix.PubSub.subscribe(Paperknight.PubSub, Rooms.topic(code))
    end

    case Rooms.call(code, {:view, player, connected?(socket)}) do
      {:ok, seat, state} ->
        {:ok,
         socket
         |> assign(
           code: code,
           player: player,
           seat: seat,
           actor: nil,
           target: nil,
           feedback: nil,
           debug: params["debug"] == "1"
         )
         |> update_battle(state)}

      {:error, :not_member} ->
        {:ok, back_to_lobby(socket, "Enter your name and room code to join.")}

      {:error, :missing} ->
        {:ok, back_to_lobby(socket, "That battle has expired or is unavailable.")}
    end
  end

  defp back_to_lobby(socket, message) do
    socket |> put_flash(:error, message) |> redirect(to: "/")
  end

  @impl true
  def handle_info({:battle, state}, socket) do
    if state.revision > socket.assigns.state.revision do
      {:noreply, update_battle(socket, state)}
    else
      {:noreply, socket}
    end
  end

  @impl true
  def handle_event("restart", _, socket) do
    %{code: code, player: player} = socket.assigns
    {:noreply, apply_result(socket, Rooms.call(code, {:restart, player}))}
  end

  def handle_event("target", %{"id" => id}, socket) do
    target = Enum.find(socket.assigns.targets, &(to_string(&1.id) == id))
    {:noreply, if(target, do: assign(socket, target: target, feedback: nil), else: socket)}
  end

  def handle_event("command", %{"action" => command}, socket) do
    {:noreply, command(socket, command)}
  end

  defp command(%{assigns: %{state: %{status: status}}} = socket, _command)
       when status != :ongoing, do: socket

  defp command(socket, "previous"), do: cycle_target(socket, -1)
  defp command(socket, "next"), do: cycle_target(socket, 1)

  defp command(socket, "cycle") do
    %{actor: actor, controllable: controllable} = socket.assigns
    assign(socket, actor: cycle(controllable, actor, 1), feedback: nil)
  end

  defp command(socket, command) do
    %{actor: actor, target: target} = socket.assigns

    result =
      case {actor, Map.get(@commands, command)} do
        {%Character{id: id}, {:move, direction}} ->
          act(socket, id, {:move, direction})

        {%Character{id: id}, {:pass, action}} ->
          act(socket, id, {:pass, action})

        {%Character{id: id}, {:attack, slot}} when not is_nil(target) ->
          if Enum.any?(attacks(actor), fn {number, _attack} -> number == slot end) do
            act(socket, id, {:attack, target.id, slot})
          else
            {:error, :invalid_attack}
          end

        _ ->
          {:error, :invalid_action}
      end

    apply_result(socket, result)
  end

  defp act(socket, id, action) do
    %{code: code, player: player} = socket.assigns
    Rooms.call(code, {:act, player, id, action})
  end

  defp apply_result(socket, result) do
    case result do
      {:error, :missing} ->
        back_to_lobby(socket, "That battle has expired or is unavailable.")

      :ok ->
        assign(socket, :feedback, nil)

      {:error, reason} ->
        assign(socket, :feedback, Map.get(@errors, reason, "That action is unavailable."))
    end
  end

  defp cycle_target(socket, step) do
    %{targets: targets, target: target} = socket.assigns
    assign(socket, target: cycle(targets, target, step), feedback: nil)
  end

  defp cycle([], _, _), do: nil

  defp cycle(characters, selected, step) do
    index = Enum.find_index(characters, &(&1.id == id(selected))) || 0
    Enum.at(characters, Integer.mod(index + step, length(characters)))
  end

  defp update_battle(socket, state) do
    characters = state.characters |> Map.values() |> Enum.sort_by(& &1.id)
    alive = Enum.filter(characters, &Character.alive?/1)
    controller = Rooms.controller(state, socket.assigns.seat)
    controllable = Enum.filter(alive, &(&1.id == controller && state.status == :ongoing))

    targets =
      if controllable == [] do
        []
      else
        alive |> Enum.reject(&(&1.team == state.current_team)) |> Enum.sort_by(& &1.position)
      end

    finished =
      state.status in [:victory, :defeat] and Enum.all?(characters, &(&1.state != :attacking))

    socket =
      if socket.assigns[:state] && socket.assigns.state.round != state.round do
        assign(socket, actor: nil, target: nil, feedback: nil)
      else
        socket
      end

    assign(socket,
      state: state,
      characters: characters,
      controllable: controllable,
      targets: targets,
      actor: retain(controllable, socket.assigns.actor),
      target: retain(targets, socket.assigns.target),
      finished: finished
    )
  end

  defp retain(characters, previous),
    do: Enum.find(characters, &(&1.id == id(previous))) || List.first(characters)

  defp id(nil), do: nil
  defp id(character), do: character.id

  defp attacks(nil), do: []

  defp attacks(character) do
    [{1, character.type.attack1()}, {2, character.type.attack2()}]
    |> Enum.uniq_by(fn {_slot, attack} -> attack.name end)
  end

  defp ready?(actor, state, action) do
    actor && state.status == :ongoing && actor.state == :idle &&
      case action do
        :offensive -> actor.offensive_available
        :tactical -> actor.tactical_available
        :both -> actor.offensive_available or actor.tactical_available
      end
  end

  defp sprite(character, motion, finished) do
    pose =
      cond do
        character.state == :defeated -> :defeated
        finished and character.state == :idle -> :victory
        character.state == :attacking -> motion.pose
        true -> character.state
      end

    default = if character.team == :heroes, do: :right, else: :left
    Sprites.get(character.type, pose, Map.get(motion, :facing, default))
  end

  defp motion_style(motion) do
    direction = if motion[:facing] == :left, do: -1, else: 1
    "--duration: #{motion[:duration] || 0}ms; --direction: #{direction}"
  end

  defp action_label(true), do: "Ready"
  defp action_label(_), do: "Spent"

  defp turn_prompt(nil, %{current_team: :enemies}), do: "Waiting for the host to act"
  defp turn_prompt(nil, _state), do: "Waiting for your teammate"

  defp turn_prompt(actor, state) do
    control =
      if actor.team == :enemies,
        do: "Host controls #{actor.name} this turn",
        else: "Controlling #{actor.name}"

    cond do
      ready?(actor, state, :both) -> control <> " · Your actions are available"
      actor.state != :idle -> control <> " · Action in progress"
      true -> control <> " · Actions spent"
    end
  end
end
