defmodule Doodlex.PartyTracker.Revision do
  @moduledoc "Compare only fields an editor can overwrite. Combat activity never invalidates a profile draft."
  @profile ~w(character_name character_class character_heritage character_level character_picture character_ac character_cdc character_max_hp)a
  @metadata ~w(name description alias)a

  def profile(c), do: Map.take(c, @profile)
  def metadata(s), do: Map.take(s, @metadata)
  def notes(c), do: Map.take(c.sheet, ~w(notes background))

  def of(fields) do
    fields
    |> Enum.sort()
    |> :erlang.term_to_binary()
    |> then(&:crypto.hash(:sha256, &1))
    |> Base.url_encode64(padding: false)
  end

  def check(fields, expected) do
    if of(fields) == expected,
      do: :ok,
      else: {:error, "Another player saved changes. Reload before saving your draft."}
  end
end
