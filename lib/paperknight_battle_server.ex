defmodule Battle do
  use GenServer
  alias Paperknight.Rooms

  @room_idle_ms :timer.minutes(15)

  def start_link({:room, code, _, _} = options) do
    GenServer.start_link(__MODULE__, options, name: Rooms.via(code))
  end

  def start_link(characters) do
    GenServer.start_link(__MODULE__, characters)
  end

  def child_spec(options) do
    %{id: __MODULE__, start: {__MODULE__, :start_link, [options]}, restart: :temporary}
  end

  @impl true
  def init({:room, code, player, name}) do
    state =
      initial_state(Rooms.roster(%{1 => name}))
      |> Map.merge(%{
        code: code,
        seats: %{player => 1},
        names: %{1 => name},
        clients: %{},
        empty_since: System.monotonic_time(:millisecond),
        revision: 0,
        round: 0,
        status: :waiting
      })

    Process.send_after(self(), :expire_room, @room_idle_ms)
    {:ok, state}
  end

  def init({characters, owner}) do
    {:ok, Map.put(initial_state(characters), :owner_ref, Process.monitor(owner))}
  end

  def init(characters), do: {:ok, initial_state(characters)}

  def topic(pid), do: "battle:" <> inspect(pid)

  def initial_state(characters) do
    %{
      characters: characters,
      current_team: :heroes,
      battlefield_size: 9,
      status: :ongoing,
      motion: %{},
      owner_ref: nil
    }
    |> check_battle_status()
  end

  def get_state(pid) do
    GenServer.call(pid, :get_state)
  end

  # Phoenix Managing Players and Room calls
  @impl true
  def handle_call({:join, player, name}, _from, %{code: _} = state) do
    cond do
      Map.has_key?(state.seats, player) ->
        {:reply, :ok, state}

      map_size(state.seats) == 2 ->
        {:reply, {:error, :full}, state}

      true ->
        names = Map.put(state.names, 2, name)
        state = %{state | seats: Map.put(state.seats, player, 2), names: names}
        {:reply, :ok, state |> reset_room() |> publish()}
    end
  end

  def handle_call({:view, player, connect?}, {pid, _}, %{code: _} = state) do
    case state.seats do
      %{^player => seat} ->
        state =
          if connect? do
            state
            |> put_in([:clients, Process.monitor(pid)], seat)
            |> Map.put(:empty_since, nil)
            |> publish()
          else
            state
          end

        {:reply, {:ok, seat, snapshot(state)}, state}

      _ ->
        {:reply, {:error, :not_member}, state}
    end
  end

  def handle_call({:restart, player}, _from, %{code: _} = state) do
    if state.seats[player] == 1 && state.status in [:victory, :defeat] &&
         Enum.all?(state.characters, fn {_id, character} -> character.state != :attacking end) do
      state = %{state | round: state.round + 1}
      {:reply, :ok, state |> reset_room() |> publish()}
    else
      {:reply, {:error, :unavailable}, state}
    end
  end

  # Main Battle Server Calls
  def handle_call({:act, player, id, action}, _from, %{code: _} = state) do
    seat = state.seats[player]

    if seat && Rooms.controller(state, seat) == id && state.status == :ongoing do
      case action do
        {:move, direction} -> move_character(state, id, direction)
        {:attack, target, number} -> attack_character(state, id, target, number)
        {:pass, :both} -> pass_action(state, id, :both)
        _ -> {:reply, {:error, :invalid_action}, state}
      end
    else
      {:reply, {:error, :not_your_turn}, state}
    end
  end

  def handle_call(_request, _from, %{code: _} = state),
    do: {:reply, {:error, :unavailable}, state}

  def handle_call(:get_state, _from, state), do: {:reply, state, state}
  def handle_call({:move, id, direction}, _from, state), do: move_character(state, id, direction)

  def handle_call({:attack, id, target, number}, _from, state),
    do: attack_character(state, id, target, number)

  def handle_call({:pass, id, action}, _from, state), do: pass_action(state, id, action)

  # Reset the character's actions
  defp switch_team(state) do
    next_team =
      if state.current_team == :heroes do
        :enemies
      else
        :heroes
      end

    updated_characters =
      Map.new(state.characters, fn {id, character} ->
        if character.team == next_team and Character.alive?(character) do
          {id, Character.reset_actions(character)}
        else
          {id, character}
        end
      end)

    %{state | current_team: next_team, characters: updated_characters}
  end

  defp check_turn(state) do
    state = check_battle_status(state)

    cond do
      state.status != :ongoing ->
        state

      team_turn_finish?(state) ->
        switch_team(state)

      true ->
        state
    end
  end

  def team_turn_finish?(state) do
    state.characters
    |> Map.values()
    |> Enum.filter(fn character ->
      character.team == state.current_team and
        Character.alive?(character)
    end)
    |> Enum.all?(fn character ->
      not character.offensive_available and
        not character.tactical_available and
        character.state == :idle
    end)
  end

  defp team_alive?(state, team) do
    state.characters
    |> Map.values()
    |> Enum.any?(fn character ->
      character.team == team and
        Character.alive?(character)
    end)
  end

  defp check_battle_status(state) do
    cond do
      state.status != :ongoing ->
        state

      not team_alive?(state, :heroes) ->
        %{state | status: :defeat}

      not team_alive?(state, :enemies) ->
        %{state | status: :victory}

      true ->
        state
    end
  end

  # Movement

  defp teammate_to_left?(player_position, state) do
    state.characters
    |> Map.values()
    |> Enum.any?(fn character ->
      character.team == state.current_team and
        Character.alive?(character) and
        character.position == player_position - 1
    end)
  end

  defp teammate_to_right?(player_position, state) do
    state.characters
    |> Map.values()
    |> Enum.any?(fn character ->
      character.team == state.current_team and
        Character.alive?(character) and
        character.position == player_position + 1
    end)
  end

  # Client API
  def move(pid, character_id, direction) do
    GenServer.call(pid, {:move, character_id, direction})
  end

  defp within_bounds?(position, battlefield_size) do
    position >= 0 and position < battlefield_size
  end

  defp position_occupied?(position, state) do
    state.characters
    |> Map.values()
    |> Enum.any?(fn character ->
      Character.alive?(character) and
        character.position == position
    end)
  end

  defp move_character(state, character_id, direction) do
    character = Map.get(state.characters, character_id)

    case validate_character(character, state) do
      :ok when direction not in [:left, :right] ->
        {:reply, {:error, :invalid_direction}, state}

      :ok ->
        case CharacterStateMachine.transition(character.state, :move) do
          {:ok, new_character_state} ->
            character = %{character | state: new_character_state}

            character =
              case direction do
                :left ->
                  if teammate_to_left?(character.position, state) do
                    Character.move_left(character, 2)
                  else
                    Character.move_left(character)
                  end

                :right ->
                  if teammate_to_right?(character.position, state) do
                    Character.move_right(character, 2)
                  else
                    Character.move_right(character)
                  end
              end

            cond do
              not within_bounds?(character.position, state.battlefield_size) ->
                {:reply, {:error, :out_of_bounds}, state}

              position_occupied?(character.position, state) ->
                {:reply, {:error, :position_occupied}, state}

              true ->
                case Character.consume_tactical(character) do
                  {:ok, character} ->
                    updated_characters =
                      Map.put(
                        state.characters,
                        character_id,
                        character
                      )

                    updated_state =
                      %{state | characters: updated_characters}
                      |> animate(character_id, :moving, direction, 500)

                    {:reply, :ok, publish(updated_state)}

                  {:error, reason} ->
                    {:reply, {:error, reason}, state}
                end
            end

          {:error, reason} ->
            {:reply, {:error, reason}, state}
        end

      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end

  # Attack

  # Client API
  def attack(pid, character_id, target_id, attack_number) do
    GenServer.call(pid, {:attack, character_id, target_id, attack_number})
  end

  def available_targets(character, state) do
    attack1 = character.type.attack1()
    attack2 = character.type.attack2()

    state.characters
    |> Map.values()
    |> Enum.filter(fn target ->
      target.team != character.team and
        Character.alive?(target) and
        (in_range?(character, target, attack1) or
           in_range?(character, target, attack2))
    end)
    |> Enum.sort_by(fn target -> target.position end)
  end

  def character_hit?(), do: true

  def in_range?(character, target, attack) do
    abs(character.position - target.position) <= attack.range
  end

  defp attack_character(state, character_id, target_id, attack_number) do
    character = Map.get(state.characters, character_id)
    target = Map.get(state.characters, target_id)

    case validate_character(character, state) do
      :ok ->
        case CharacterStateMachine.transition(character.state, :attack) do
          {:ok, new_character_state} ->
            character = %{character | state: new_character_state}

            attack_type =
              case attack_number do
                1 -> character.type.attack1()
                2 -> character.type.attack2()
                _ -> nil
              end

            case validate_target(character, target, attack_type) do
              :ok ->
                case Character.consume_offensive(character) do
                  {:ok, character} ->
                    {hit?, target} = apply_hit(target, attack_type)
                    facing = if target.position < character.position, do: :left, else: :right

                    updated_characters =
                      state.characters
                      |> Map.put(character_id, character)
                      |> Map.put(target_id, target)

                    updated_state =
                      %{state | characters: updated_characters}
                      |> animate(character_id, attack_type.name, facing, 800)
                      |> animate_hit(hit?, target, facing)
                      |> check_battle_status()

                    {:reply, :ok, publish(updated_state)}

                  {:error, reason} ->
                    {:reply, {:error, reason}, state}
                end

              {:error, reason} ->
                {:reply, {:error, reason}, state}
            end

          {:error, reason} ->
            {:reply, {:error, reason}, state}
        end

      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end

  defp validate_character(character, state) do
    cond do
      state.status != :ongoing ->
        {:error, :battle_over}

      is_nil(character) ->
        {:error, :character_not_found}

      not Character.alive?(character) ->
        {:error, :character_defeated}

      character.team != state.current_team ->
        {:error, :not_your_turn}

      true ->
        :ok
    end
  end

  defp validate_target(character, target, attack) do
    cond do
      is_nil(attack) ->
        {:error, :invalid_attack}

      is_nil(target) ->
        {:error, :target_not_found}

      not Character.alive?(target) ->
        {:error, :target_defeated}

      character.team == target.team ->
        {:error, :friendly_fire}

      not in_range?(character, target, attack) ->
        {:error, :out_of_range}

      true ->
        :ok
    end
  end

  defp apply_hit(target, attack) do
    with true <- character_hit?(),
         {:ok, hit_state} <- CharacterStateMachine.transition(target.state, :hit) do
      target = Character.take_damage(target, attack.damage)

      if Character.alive?(target) do
        {true, %{target | state: hit_state}}
      else
        {:ok, defeated} = CharacterStateMachine.transition(target.state, :fatal_hit)
        {true, %{target | state: defeated}}
      end
    else
      _ -> {false, target}
    end
  end

  defp animate(state, id, pose, facing, duration) do
    token = System.unique_integer([:positive])
    Process.send_after(self(), {:action_finished, id, token}, duration)
    put_in(state.motion[id], %{pose: pose, facing: facing, duration: duration, token: token})
  end

  defp animate_hit(state, false, _target, _facing), do: state

  defp animate_hit(state, true, target, facing) do
    opposite = if facing == :left, do: :right, else: :left

    case target.state do
      :stunned -> animate(state, target.id, :stunned, opposite, 1000)
      :defeated -> put_in(state.motion[target.id], %{facing: opposite})
    end
  end

  defp reset_room(state), do: Map.merge(state, initial_state(Rooms.roster(state.names)))

  defp snapshot(state) do
    state
    |> Map.drop([:seats, :clients, :empty_since, :owner_ref, :names])
    |> Map.put(:online, MapSet.new(Map.values(state.clients)))
  end

  defp publish(%{code: code} = state) do
    state = %{state | revision: state.revision + 1}
    Phoenix.PubSub.broadcast(Paperknight.PubSub, Rooms.topic(code), {:battle, snapshot(state)})
    state
  end

  defp publish(state) do
    if state.owner_ref do
      Phoenix.PubSub.broadcast(Paperknight.PubSub, topic(self()), {:battle, self(), state})
    end

    state
  end

  @impl true
  def handle_info({:action_finished, id, token}, state) do
    with %{token: ^token} <- state.motion[id],
         {:ok, :idle} <- CharacterStateMachine.transition(state.characters[id].state, :finished) do
      state = put_in(state.characters[id].state, :idle)
      {:noreply, state |> check_turn() |> publish()}
    else
      _ -> {:noreply, state}
    end
  end

  def handle_info({:DOWN, ref, :process, _pid, _reason}, %{owner_ref: ref} = state) do
    {:stop, :normal, state}
  end

  def handle_info({:DOWN, ref, :process, _pid, _reason}, %{clients: clients} = state) do
    clients = Map.delete(clients, ref)
    empty_since = if map_size(clients) == 0, do: System.monotonic_time(:millisecond)
    {:noreply, publish(%{state | clients: clients, empty_since: empty_since})}
  end

  def handle_info(:expire_room, state) do
    idle =
      if state.empty_since, do: System.monotonic_time(:millisecond) - state.empty_since, else: 0

    if idle >= @room_idle_ms do
      {:stop, :normal, state}
    else
      Process.send_after(self(), :expire_room, @room_idle_ms - idle)
      {:noreply, state}
    end
  end

  # Passing Turn

  def pass(pid, character_id, action_type) do
    GenServer.call(pid, {:pass, character_id, action_type})
  end

  defp pass_action(state, character_id, action_type) do
    character = Map.get(state.characters, character_id)

    case validate_character(character, state) do
      :ok when character.state != :idle ->
        {:reply, {:error, :character_busy}, state}

      :ok when action_type not in [:offensive, :tactical, :both] ->
        {:reply, {:error, :invalid_action}, state}

      :ok ->
        character =
          case action_type do
            :offensive ->
              %{character | offensive_available: false}

            :tactical ->
              %{character | tactical_available: false}

            :both ->
              %{character | offensive_available: false, tactical_available: false}
          end

        updated_characters =
          Map.put(state.characters, character_id, character)

        updated_state = %{state | characters: updated_characters}

        updated_state = check_turn(updated_state)

        {:reply, :ok, publish(updated_state)}

      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end
end
