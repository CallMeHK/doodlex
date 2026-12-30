defmodule Doodlex.PartyTrackerFixtures do
  alias Doodlex.PartyTracker.{Character, Session}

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
    {:ok, character} = Character.create(character_attrs(session, overrides))
    character
  end
end
