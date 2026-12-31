defmodule Doodlex.Repo.Migrations.ExpandPartyTracker do
  use Ecto.Migration

  def change do
    alter table(:sessions) do
      add :mode, :string, null: false, default: "open"
      add :archived, :boolean, null: false, default: false
      add :board, :map, null: false, default: "{}"
    end

    alter table(:characters) do
      add :sheet, :map, null: false, default: "{}"
      add :deleted, :boolean, null: false, default: false
      add :pin_hash, :string
      add :pin_retry, :integer, null: false, default: 0
    end

    create index(:characters, [:session_id, :deleted])
  end
end
