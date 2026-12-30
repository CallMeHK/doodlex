defmodule Doodlex.PartyTrackerTest do
  use Doodlex.DataCase

  import Doodlex.PartyTrackerFixtures
  alias Doodlex.PartyTracker.{Character, Session}

  @tag priority: :p2
  test "a session requires a name, description and nonblank alias" do
    changeset = Session.changeset(%Session{}, %{alias: "   "})

    assert errors_on(changeset) == %{
             name: ["can't be blank"],
             description: ["can't be blank"],
             alias: ["can't be blank"]
           }
  end

  @tag priority: :p1
  test "renaming an alias preserves the shared session link and its roster" do
    session = session_fixture()
    character = character_fixture(session)
    assert {:error, _} = Session.update(session.id, %{alias: ""})
    assert Session.get_by_alias(session.alias) == session

    assert {:ok, updated} = Session.update(session.id, %{alias: "new-name"})
    assert updated.id == session.id
    assert Session.get_by_alias("new-name") == updated
    assert is_nil(Session.get_by_alias(session.alias))
    assert Character.get_by_session(updated.id) == [character]
  end

  @tag priority: :p1
  test "an ambiguous legacy alias never selects an arbitrary campaign" do
    first = session_fixture(%{alias: "shared"})
    second = session_fixture(%{alias: "shared"})
    assert is_nil(Session.get_by_alias("shared"))
    assert Session.get(first.id) == first
    assert Session.get(second.id) == second
  end

  @tag priority: :p2
  test "tracker lookups reject partial and out-of-range IDs" do
    session = session_fixture()
    player = character_fixture(session)

    assert Character.get(to_string(player.id)) == player
    refute Character.get("#{player.id}x")
    refute Character.get("9223372036854775808")
    refute Session.get("#{session.id}x")
    refute Session.get(nil)
  end

  @tag priority: :p1
  test "saving from an old tab never recreates a deleted character or changes a peer" do
    session = session_fixture()
    player = character_fixture(session)
    peer = character_fixture(session, %{character_name: "Fern"})
    assert {:ok, _} = Character.delete(player.id)

    assert {:error, _} = Character.update(player.id, %{character_name: "Fox"})
    assert {:error, _} = Character.update_hp(player.id, -5)
    assert Character.get_by_session(session.id) == [peer]
  end

  @tag priority: :p1
  test "browser params start at full HP, while explicit starting HP is preserved" do
    session = session_fixture()
    params = Map.new(character_attrs(session), fn {k, v} -> {to_string(k), to_string(v)} end)

    assert {:ok, %Character{character_current_hp: 12, character_max_hp: 12}} =
             Character.create(params)

    assert character_fixture(session, %{character_name: "Ash", character_current_hp: 3}).character_current_hp ==
             3
  end

  @tag priority: :p1
  test "a character must have a positive max HP so the health bar can render" do
    session = session_fixture()

    for hp <- [0, -1] do
      changeset =
        Character.changeset(
          %Character{},
          character_attrs(session, %{character_max_hp: hp, character_current_hp: 0})
        )

      assert errors_on(changeset).character_max_hp == ["must be greater than 0"]
    end
  end

  @tag priority: :p0
  test "damage and healing accumulate, clamp, and persist after each change" do
    %{id: id} = character_fixture(session_fixture())

    for {delta, expected} <- [{-5, 7}, {-10, 0}, {-1, 0}, {5, 5}, {10, 12}, {1, 12}] do
      assert {:ok, %{character_current_hp: ^expected}} = Character.update_hp(id, delta)
      assert Character.get(id).character_current_hp == expected
    end
  end

  @tag priority: :p0
  test "edits and deletes affect only the selected character" do
    first = session_fixture()
    other = session_fixture()
    player = character_fixture(first, %{character_current_hp: 6})
    peer = character_fixture(other)

    assert {:ok, edited} = Character.update(player.id, %{character_name: "River"})
    assert edited.character_current_hp == 6
    assert Character.get_by_session(first.id) == [edited]
    assert {:ok, _} = Character.delete(player.id)
    assert is_nil(Character.get(player.id))
    assert Character.get_by_session(first.id) == []
    assert Character.get_by_session(other.id) == [peer]
    assert {:error, _} = Character.delete(player.id)
  end
end
