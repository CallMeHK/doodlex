defmodule Doodlex.PartyTracker.Sheet do
  @moduledoc "Portable character data and combat rules. Ownership and undo state are local."
  alias Doodlex.PartyTracker.Character

  @fields ~w(character_name character_class character_heritage character_picture character_level character_max_hp character_current_hp character_ac character_cdc)a
  @portable ~w(notes background counters conditions initiative temp successes failures)

  def export(c),
    do:
      Jason.encode!(
        %{version: 1, character: Map.take(c, @fields), sheet: Map.take(c.sheet, @portable)},
        pretty: true
      )

  def import_json(json) when is_binary(json) and byte_size(json) <= 200_000 do
    with {:ok, %{"version" => 1, "character" => attrs, "sheet" => sheet}}
         when is_map(attrs) and is_map(sheet) <- Jason.decode(json),
         true <- valid_sheet?(sheet) do
      {:ok, Map.take(attrs, Enum.map(@fields, &to_string/1)), Map.take(sheet, @portable)}
    else
      _ -> {:error, "Choose a valid Doodlex character JSON file."}
    end
  end

  def import_json(_), do: {:error, "Invalid file or larger than 200 KB."}

  defp valid_sheet?(s) do
    Enum.all?(~w(notes background), &text?(Map.get(s, &1, ""), 4000)) and
      Enum.all?(~w(successes failures), &(Map.get(s, &1, 0) in 0..3)) and
      Map.get(s, "initiative", 0) in -99..999 and Map.get(s, "temp", 0) in 0..99999 and
      is_list(Map.get(s, "conditions", [])) and
      length(Map.get(s, "conditions", [])) <= 20 and
      Enum.all?(Map.get(s, "conditions", []), &text?(&1, 40)) and
      is_map(Map.get(s, "counters", %{})) and map_size(Map.get(s, "counters", %{})) <= 30 and
      Enum.all?(Map.get(s, "counters", %{}), fn
        {name, [n, m]} -> text?(name, 40) and m in 1..999 and n in 0..m
        _ -> false
      end)
  end

  def text?(s, n), do: is_binary(s) and byte_size(s) <= n

  def number(v, range) when is_binary(v) and byte_size(v) <= 10 do
    case Integer.parse(v) do
      {n, ""} -> if n in range, do: {:ok, n}, else: :error
      _ -> :error
    end
  end

  def number(_, _), do: :error

  def portrait?("data:image/jpeg;base64," <> data) when byte_size(data) <= 120_000 do
    match?({:ok, <<255, 216, 255, _::binary>>}, Base.decode64(data))
  end

  def portrait?(url) when is_binary(url) and byte_size(url) <= 2048 do
    String.starts_with?(url, ["/images/", "https://", "http://"])
  end

  def portrait?(_), do: false

  def new(attrs, session_id, sheet, hash) do
    attrs = Map.new(attrs, fn {k, v} -> {to_string(k), v} end)

    attrs =
      attrs
      |> Map.put("session_id", session_id)
      |> Map.put_new("character_current_hp", attrs["character_max_hp"])

    %Character{sheet: sheet, pin_hash: hash} |> Character.changeset(attrs) |> validate()
  end

  def validate(cs) do
    cs
    |> Ecto.Changeset.validate_change(:character_picture, fn key, url ->
      if portrait?(url), do: [], else: [{key, "Use a portrait or image URL"}]
    end)
    |> Ecto.Changeset.validate_length(:character_name, max: 100)
    |> Ecto.Changeset.validate_length(:character_class, max: 100)
    |> Ecto.Changeset.validate_length(:character_heritage, max: 100)
    |> Ecto.Changeset.validate_number(:character_level,
      greater_than_or_equal_to: 0,
      less_than: 10000
    )
    |> Ecto.Changeset.validate_number(:character_ac, greater_than: -10000, less_than: 10000)
    |> Ecto.Changeset.validate_number(:character_cdc, greater_than: -10000, less_than: 10000)
    |> Ecto.Changeset.validate_number(:character_max_hp, less_than_or_equal_to: 99999)
  end

  def apply_action(c, "hp", %{"amount" => value, "kind" => kind})
      when kind in ["damage", "heal", "temporary"] do
    with {:ok, n} <- number(value, 1..99999) do
      s = c.sheet
      before = c.character_current_hp
      temp = Map.get(s, "temp", 0)

      {hp, left} =
        case kind do
          "damage" -> {max(0, before - max(0, n - temp)), max(0, temp - n)}
          "heal" -> {min(c.character_max_hp, before + n), temp}
          "temporary" -> {before, max(temp, n)}
        end

      if {before, temp} == {hp, left} do
        {:error, "No HP change."}
      else
        undo = Map.put(Map.take(s, ~w(temp successes failures)), "hp", before)
        s = if hp > 0, do: Map.drop(s, ~w(successes failures)), else: s

        {:ok, %{character_current_hp: hp, sheet: Map.merge(s, %{"temp" => left, "undo" => undo})},
         "#{kind} #{n} · #{before} → #{hp} HP · #{left} temporary"}
      end
    end
  end

  def apply_action(%{sheet: %{"undo" => before}} = c, "undo", _) do
    s = Map.merge(Map.drop(c.sheet, ~w(undo temp successes failures)), Map.delete(before, "hp"))

    {:ok, %{character_current_hp: min(before["hp"], c.character_max_hp), sheet: s},
     "undid last HP change"}
  end

  def apply_action(c, "initiative", %{"score" => score}) do
    with {:ok, n} <- number(score, -99..999), do: changed(c, "initiative", n, "initiative #{n}")
  end

  def apply_action(%{character_current_hp: 0} = c, "save", %{"mark" => mark})
      when mark in ["successes", "failures", "reset"] do
    s = c.sheet

    cond do
      mark == "reset" -> {:ok, %{sheet: Map.drop(s, ~w(successes failures))}, "reset death saves"}
      s["successes"] == 3 or s["failures"] == 3 -> :error
      true -> changed(c, mark, Map.get(s, mark, 0) + 1, "death save · #{mark}")
    end
  end

  def apply_action(c, "condition", %{"name" => name}) when is_binary(name) do
    name = String.trim(name)
    current = Map.get(c.sheet, "conditions", [])

    cond do
      name == "" or not text?(name, 40) -> :error
      name in current -> changed(c, "conditions", List.delete(current, name), "cleared #{name}")
      length(current) < 20 -> changed(c, "conditions", [name | current], "gained #{name}")
      true -> :error
    end
  end

  def apply_action(c, "bio", %{"notes" => notes, "background" => background}) do
    if text?(notes, 4000) and text?(background, 4000) do
      {:ok, %{sheet: Map.merge(c.sheet, %{"notes" => notes, "background" => background})},
       "updated notes"}
    else
      :error
    end
  end

  def apply_action(c, "counter", %{"name" => name, "limit" => limit, "type" => type})
      when is_binary(name) and type in ["spell", "resource"] do
    name = if type == "spell", do: "Spell slots L#{name}", else: String.trim(name)
    counters = Map.get(c.sheet, "counters", %{})

    with true <-
           name != "" and text?(name, 40) and map_size(counters) < 30 and
             not Map.has_key?(counters, name),
         {:ok, n} <- number(limit, 1..999) do
      changed(c, "counters", Map.put(counters, name, [n, n]), "added #{name}")
    else
      _ -> :error
    end
  end

  def apply_action(c, "adjust", %{"name" => name, "by" => by}) when by in ["1", "-1", "remove"] do
    counters = Map.get(c.sheet, "counters", %{})

    case counters[name] do
      [n, m] ->
        next =
          if by == "remove",
            do: Map.delete(counters, name),
            else: Map.put(counters, name, [min(m, max(0, n + String.to_integer(by))), m])

        changed(c, "counters", next, "#{name} · #{by}")

      _ ->
        :error
    end
  end

  def apply_action(_, _, _), do: :error
  defp changed(c, key, value, msg), do: {:ok, %{sheet: Map.put(c.sheet, key, value)}, msg}
end
