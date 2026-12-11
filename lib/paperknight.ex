defmodule Character do
  defstruct [
    :id,
    :type,
    :name,
    :health,
    :max_health,
    :position,
    :team,
    offensive_available: true,
    tactical_available: true,
    state: :idle
  ]

  def move_left(character, distance \\ 1) do
    %{character | position: character.position - distance}
  end

  def move_right(character, distance \\ 1) do
    %{character | position: character.position + distance}
  end

  def take_damage(character, damage) do
    %{character | health: max(0, character.health - damage)}
  end

  def heal(character, health) do
    %{character | health: min(character.max_health, character.health + health)}
  end

  def alive?(character) do
    character.health > 0
  end

  def reset_actions(character) do
    %{character | offensive_available: true, tactical_available: true}
  end

  def consume_offensive(%Character{offensive_available: true} = character) do
    {:ok, %{character | offensive_available: false}}
  end

  def consume_offensive(%Character{}) do
    {:error, :already_consumed}
  end

  def consume_tactical(%Character{tactical_available: true} = character) do
    {:ok, %{character | tactical_available: false}}
  end

  def consume_tactical(%Character{}) do
    {:error, :already_consumed}
  end
end

defmodule CharacterFactory do
  def create(_, name, _, _, _) when not is_binary(name) or name == "" do
    {:error, :invalid_name}
  end

  def create(:knight, name, position, team, id_number) do
    {:ok,
     %Character{
       id: id_number,
       type: Knight,
       name: name,
       health: 100,
       max_health: 100,
       position: position,
       team: team
     }}
  end

  def create(:stapler, name, position, team, id_number) do
    {:ok,
     %Character{
       id: id_number,
       type: Stapler,
       name: name,
       health: 100,
       max_health: 100,
       position: position,
       team: team
     }}
  end

  def create(_, _, _, _, _) do
    {:error, :invalid_character_type}
  end
end

defmodule CharacterBehavior do
  @callback attack1() :: map()
  @callback attack2() :: map()
end

defmodule Knight do
  @behaviour CharacterBehavior

  @impl true
  def attack1() do
    %{
      name: :slash,
      damage: 25,
      range: 1
    }
  end

  @impl true
  def attack2() do
    %{
      name: :stab,
      damage: 15,
      range: 2
    }
  end
end

defmodule Stapler do
  @behaviour CharacterBehavior

  @impl true
  def attack1() do
    %{name: :chomp, damage: 30, range: 1}
  end

  @impl true
  def attack2() do
    # The behavior requires two slots. The UI displays identical attacks once.
    attack1()
  end
end

defmodule CharacterStateMachine do
  # Defeated
  def transition(:defeated, _), do: {:error, :defeated}
  def transition(_, :fatal_hit), do: {:ok, :defeated}

  # Idle
  def transition(:idle, :attack), do: {:ok, :attacking}
  def transition(:idle, :move), do: {:ok, :moving}
  def transition(:idle, :hit), do: {:ok, :stunned}

  # Moving
  def transition(:moving, :finished), do: {:ok, :idle}
  def transition(:moving, :hit), do: {:error, :dodged}
  def transition(:moving, :attack), do: {:error, :moving}
  def transition(:moving, :move), do: {:error, :moving}

  # Attacking
  def transition(:attacking, :finished), do: {:ok, :idle}
  def transition(:attacking, :hit), do: {:ok, :stunned}
  def transition(:attacking, :move), do: {:error, :attacking}
  def transition(:attacking, :attack), do: {:error, :attacking}

  # Stunned
  def transition(:stunned, :finished), do: {:ok, :idle}
  def transition(:stunned, :hit), do: {:ok, :stunned}
  def transition(:stunned, :attack), do: {:error, :stunned}
  def transition(:stunned, :move), do: {:error, :stunned}

  # Fallback
  def transition(_, _), do: {:error, :invalid_transition}
end
