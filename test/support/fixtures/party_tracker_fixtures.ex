defmodule Doodlex.PartyTrackerFixtures do
  alias Doodlex.PartyTracker.{Table, Revision, Session}

  def session_fixture(attrs \\ %{}) do
    defaults = %{
      name: "Northbound",
      description: "An expedition across the ice",
      alias: "north-#{System.unique_integer([:positive])}"
    }

    {:ok, session} = Session.create(Map.merge(defaults, attrs))
    session
  end

  def character_attrs(session, overrides \\ %{}) do
    Map.merge(
      %{
        session_id: session.id,
        character_name: "Pip",
        character_class: "Ranger",
        character_heritage: "Human",
        character_picture: "/images/beer-mug-icon.svg",
        character_level: 2,
        character_max_hp: 12,
        character_ac: 15,
        character_cdc: 13
      },
      overrides
    )
  end

  def character_fixture(session, overrides \\ %{}) do
    {:ok, character} =
      Table.create(session.id, %{gm: true}, character_attrs(session, overrides), nil)

    character
  end

  def edit_character(c, attrs) do
    rev = Revision.of(Revision.profile(c))

    Table.character(
      c.session_id,
      c.id,
      %{gm: false, keys: %{}},
      "edit",
      Map.put(attrs, :revision, rev)
    )
  end

  def delete_character(c),
    do: Table.character(c.session_id, c.id, %{gm: false, keys: %{}}, "delete", %{})

  def change_hp(c, delta) do
    Table.character(c.session_id, c.id, %{gm: false, keys: %{}}, "hp", %{
      "kind" => if(delta < 0, do: "damage", else: "heal"),
      "amount" => to_string(abs(delta))
    })
  end

  def edit_session(s, attrs), do: Session.update(s.id, attrs, Revision.of(Revision.metadata(s)))
end
