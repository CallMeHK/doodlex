defmodule Doodlex.PartyTracker.Session do
  use Ecto.Schema
  import Ecto.Changeset
  import Ecto.Query, only: [from: 2]
  alias Doodlex.Repo
  alias Doodlex.PartyTracker.Session

  @primary_key {:id, :binary_id, autogenerate: true}

  schema "sessions" do
    field :mode, :string, default: "open"
    field :archived, :boolean, default: false
    field :board, :map, default: %{}
    field :name, :string
    field :description, :string
    field :alias, :string

    timestamps(type: :utc_datetime)
  end

  def changeset(form, params \\ %{}) do
    form
    |> cast(params, [:name, :description, :alias])
    |> validate_required([:name, :description, :alias])
  end

  def create(attrs) do
    save(%Session{}, attrs)
  end

  # Serialize the uniqueness check with the write, including competing GM tabs.
  # Legacy duplicates remain reachable by UUID and can be renamed independently.
  defp save(session, attrs) do
    Repo.transact(
      fn ->
        if session.id && get(session.id).archived do
          {:error, "Archived session"}
        else
          session
          |> changeset(attrs)
          |> unsafe_validate_unique(:alias, Repo)
          |> Repo.insert_or_update()
        end
      end,
      mode: :immediate
    )
  end

  def get(id) do
    case Ecto.UUID.cast(id) do
      {:ok, uuid} -> Repo.get(Session, uuid)
      :error -> nil
    end
  end

  def get_by_alias(alias) do
    # Older databases can have duplicate aliases. Only resolve an unambiguous link.
    case Repo.all(from s in Session, where: s.alias == ^alias, limit: 2) do
      [session] -> session
      _ -> nil
    end
  end

  def all do
    from(s in Session, select: s)
    |> Repo.all()
  end

  def update(id, attrs) do
    case get(id) do
      %Session{} = session ->
        save(session, attrs)

      nil ->
        {:error, "Session not found"}
    end
  end
end
