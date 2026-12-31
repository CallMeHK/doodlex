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

  def listing(ids) do
    Repo.all(
      from c in Character,
        where: not c.deleted and c.session_id in ^ids,
        select: map(c, [:id, :session_id, :character_name])
    )
  end

  def get_by_session(session_id) do
    from(c in Character,
      where: c.session_id == ^session_id and not c.deleted,
      select: c
    )
    |> Repo.all()
  end
end
