defmodule PaperknightWeb.Sprites do
  # Each pose has its own native facing. The slash artwork points left.
  @sprites %{
    Knight => %{
      idle: {"knight-idle", :right},
      moving: {"knight-moving", :right},
      slash: {"knight-slash", :left},
      stab: {"knight-stab", :right},
      stunned: {"knight-stunned", :right},
      defeated: {"knight-defeated", :right},
      victory: {"knight-idle", :right}
    },
    Stapler => %{
      idle: {"stapler-idle", :left},
      moving: {"stapler-moving", :left},
      chomp: {"stapler-chomp", :left},
      stunned: {"stapler-moving", :left},
      defeated: {"stapler-defeated", :left},
      victory: {"stapler-victory", :left}
    }
  }

  def get(type, pose, facing) do
    poses = Map.fetch!(@sprites, type)
    {file, native} = Map.get_lazy(poses, pose, fn -> Map.fetch!(poses, :idle) end)
    {path(file), if(native == facing, do: 1, else: -1)}
  end

  def paths do
    for {_type, poses} <- @sprites, {_pose, {file, _native}} <- poses, uniq: true, do: path(file)
  end

  defp path(file), do: "/art/#{file}.png"
end
