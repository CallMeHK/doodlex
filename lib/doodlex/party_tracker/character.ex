defmodule Doodlex.PartyTracker.Character do
  use Ecto.Schema
  import Ecto.Changeset
  import Ecto.Query, only: [from: 2]
  alias Doodlex.Repo
  alias Doodlex.PartyTracker.Character

  schema "characters" do
    field :sheet, :map, default: %{}
    field :deleted, :boolean, default: false
    field :pin_hash, :string, redact: true
    field :pin_retry, :integer, default: 0
    field :character_name, :string
    field :character_class, :string
    field :character_heritage, :string
    field :character_picture, :string
    field :character_level, :integer
    field :character_max_hp, :integer
    field :character_current_hp, :integer
    field :character_ac, :integer
    field :character_cdc, :integer
    field :session_id, :binary_id

    timestamps(type: :utc_datetime)
  end

  def changeset(form, params \\ %{}) do
    form
    |> cast(params, [
      :character_name,
      :character_class,
      :character_heritage,
      :character_picture,
      :character_level,
      :character_max_hp,
      :character_current_hp,
      :character_ac,
      :character_cdc,
      :session_id
    ])
    |> validate_required([
      :character_name,
      :character_class,
      :character_heritage,
      :character_picture,
      :character_level,
      :character_max_hp,
      :character_current_hp,
      :character_ac,
      :character_cdc,
      :session_id
    ])
    |> validate_number(:character_max_hp, greater_than: 0)
    |> clamp_hp()
    |> unique_constraint(:character_name)
  end

  defp clamp_hp(%{valid?: true} = changeset) do
    hp = get_field(changeset, :character_current_hp)
    maximum = get_field(changeset, :character_max_hp)
    put_change(changeset, :character_current_hp, hp |> max(0) |> min(maximum))
  end

  defp clamp_hp(changeset), do: changeset

  def subscribe(session_id) do
    Phoenix.PubSub.subscribe(Doodlex.PubSub, "session:#{session_id}")
  end

  # Peers reload the row so a late notification cannot revert a newer write.
  defp notify({:ok, character} = result) do
    Phoenix.PubSub.broadcast_from(
      Doodlex.PubSub,
      self(),
      "session:#{character.session_id}",
      {:character_changed, character.id}
    )

    result
  end

  defp notify(error), do: error

  def create(%{"character_max_hp" => character_max_hp} = attrs) do
    %Character{}
    |> Character.changeset(Map.merge(%{"character_current_hp" => character_max_hp}, attrs))
    |> Repo.insert()
    |> notify()
  end

  def create(%{character_max_hp: _} = attrs) do
    map_with_strings =
      for {key, value} <- attrs do
        {Atom.to_string(key), value}
      end
      |> Map.new()

    create(map_with_strings)
  end

  @max_id 9_223_372_036_854_775_807

  def get(id) do
    with {:ok, id} <- valid_id(id), do: Repo.get_by(Character, id: id, deleted: false)
  end

  defp valid_id(id) do
    # URL parameters must fit SQLite's signed 64-bit integer primary key.
    case Ecto.Type.cast(:id, id) do
      {:ok, id} when is_integer(id) and id > 0 and id <= @max_id ->
        {:ok, id}

      _ ->
        nil
    end
  end

  def update(id, changes) do
    # Acquire SQLite's write lock before reading HP for a max-HP edit.
    Repo.transact(
      fn ->
        case get(id) do
          nil ->
            {:error, "Character not found"}

          character ->
            character
            |> changeset(changes)
            |> delete_change(:session_id)
            |> Repo.update()
        end
      end,
      mode: :immediate
    )
    |> notify()
  end

  def delete(id) do
    with %Character{} = character <- get(id),
         {:ok, _} <- notify(Repo.update(change(character, deleted: true), stale_error_field: :id)) do
      {:ok, "Character deleted successfully"}
    else
      nil -> {:error, "Character not found"}
      error -> error
    end
  end

  def all do
    from(t in Character, where: not t.deleted, select: t)
    |> Repo.all()
  end

  def get_by_session(session_id) do
    from(c in Character,
      where: c.session_id == ^session_id and not c.deleted,
      select: c
    )
    |> Repo.all()
  end

  def update_hp(id, change) when is_integer(change) do
    case valid_id(id) do
      {:ok, id} -> apply_delta(id, change |> max(-@max_id) |> min(@max_id))
      nil -> {:error, "Character not found"}
    end
  end

  defp apply_delta(id, delta) do
    now = DateTime.utc_now(:second)

    query =
      from c in Character,
        where: c.id == ^id and not c.deleted,
        update: [
          set: [
            character_current_hp:
              fragment(
                "max(0, min(?, ? + ?))",
                c.character_max_hp,
                c.character_current_hp,
                ^delta
              ),
            updated_at: ^now
          ]
        ],
        select: c

    case Repo.update_all(query, []) do
      {1, [character]} -> notify({:ok, character})
      {0, []} -> {:error, "Character not found"}
    end
  end
end
