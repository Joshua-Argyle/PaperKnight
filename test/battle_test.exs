defmodule BattleTest do
  use ExUnit.Case, async: true

  defp battle(specs) do
    characters =
      Map.new(specs, fn {id, type, team, position, health} ->
        {:ok, character} = CharacterFactory.create(type, "Fighter #{id}", position, team, id)
        {id, %{character | health: health}}
      end)

    pid = start_supervised!({Battle, {characters, self()}}, id: make_ref())
    :ok = Phoenix.PubSub.subscribe(Paperknight.PubSub, Battle.topic(pid))
    pid
  end

  test "movement respects desk edges, leaps over allies, and cannot land on enemies" do
    pid =
      battle([
        {1, :knight, :heroes, 0, 100},
        {2, :knight, :heroes, 1, 100},
        {3, :stapler, :enemies, 3, 100}
      ])

    assert Battle.move(pid, 1, :left) == {:error, :out_of_bounds}
    assert Battle.move(pid, 2, :right) == :ok
    assert_receive {:battle, ^pid, %{characters: %{2 => %{state: :moving, position: 2}}}}
    assert Battle.move(pid, 1, :right) == :ok
    assert_receive {:battle, ^pid, %{characters: %{1 => %{state: :moving, position: 1}}}}
    assert_receive {:battle, ^pid, %{characters: %{1 => %{state: :idle}}}}, 800

    blocked =
      battle([
        {1, :knight, :heroes, 0, 100},
        {2, :knight, :heroes, 1, 100},
        {3, :stapler, :enemies, 2, 100}
      ])

    assert Battle.move(blocked, 1, :right) == {:error, :position_occupied}
  end

  test "an actual two-slot hop publishes the landing position" do
    pid =
      battle([
        {1, :knight, :heroes, 0, 100},
        {2, :knight, :heroes, 1, 100},
        {3, :stapler, :enemies, 3, 100}
      ])

    assert Battle.move(pid, 1, :right) == :ok

    assert_receive {:battle, ^pid,
                    %{
                      characters: %{1 => %{position: 2, tactical_available: false}},
                      motion: %{1 => %{facing: :right, duration: 500}}
                    }}
  end

  test "attack timing, passing and the next team's manual attack use authoritative state" do
    pid = battle([{1, :knight, :heroes, 2, 100}, {2, :stapler, :enemies, 4, 100}])

    assert Battle.attack(pid, 1, 2, 1) == {:error, :out_of_range}
    assert Battle.pass(pid, 1, :tactical) == :ok
    assert Battle.attack(pid, 1, 2, 2) == :ok

    assert_receive {:battle, ^pid,
                    %{
                      characters: %{2 => %{health: 85, state: :stunned}},
                      motion: %{1 => %{pose: :stab, facing: :right}, 2 => %{facing: :left}}
                    }}

    assert_receive {:battle, ^pid,
                    %{current_team: :enemies, characters: %{2 => %{state: :stunned}}}},
                   1200

    assert Battle.move(pid, 2, :left) == {:error, :stunned}

    assert_receive {:battle, ^pid,
                    %{characters: %{2 => %{state: :idle}}, current_team: :enemies}},
                   600

    assert Battle.move(pid, 2, :left) == :ok
    assert_receive {:battle, ^pid, %{characters: %{2 => %{state: :idle, position: 3}}}}, 800
    assert Battle.attack(pid, 2, 1, 1) == :ok

    assert_receive {:battle, ^pid,
                    %{
                      characters: %{1 => %{health: 70, state: :stunned}},
                      motion: %{2 => %{pose: :chomp, facing: :left}}
                    }}
  end

  test "a finishing hit preserves the defeated pose and blocks further commands" do
    pid = battle([{1, :knight, :heroes, 2, 100}, {2, :stapler, :enemies, 3, 25}])
    assert Battle.attack(pid, 1, 2, 1) == :ok

    assert_receive {:battle, ^pid,
                    %{
                      status: :victory,
                      characters: %{1 => %{state: :attacking}, 2 => %{state: :defeated}}
                    }}

    assert Battle.move(pid, 1, :left) == {:error, :battle_over}

    assert_receive {:battle, ^pid,
                    %{
                      status: :victory,
                      characters: %{1 => %{state: :idle}, 2 => %{state: :defeated}}
                    }},
                   1200
  end

  test "the enemy can win after heroes pass" do
    pid = battle([{1, :knight, :heroes, 2, 30}, {2, :stapler, :enemies, 3, 100}])
    assert Battle.pass(pid, 1, :both) == :ok
    assert Battle.attack(pid, 2, 1, 1) == :ok
    assert %{status: :defeat, characters: %{1 => %{state: :defeated}}} = Battle.get_state(pid)
  end

  test "a dodge animates the attack without damaging or stunning the target" do
    pid = battle([{1, :knight, :heroes, 2, 100}, {2, :stapler, :enemies, 3, 100}])
    :sys.replace_state(pid, &put_in(&1.characters[2].state, :moving))

    assert Battle.attack(pid, 1, 2, 1) == :ok

    assert_receive {:battle, ^pid,
                    %{
                      characters: %{
                        1 => %{state: :attacking},
                        2 => %{health: 100, state: :moving}
                      },
                      motion: %{1 => %{pose: :slash}}
                    }}

    refute Map.has_key?(Battle.get_state(pid).motion, 2)
  end
end
