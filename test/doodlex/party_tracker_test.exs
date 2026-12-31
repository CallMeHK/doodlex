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
    assert {:error, _} = edit_session(session, %{alias: ""})
    assert Session.get_by_alias(session.alias) == Session.get(session.id)

    assert {:ok, updated} = edit_session(session, %{alias: "new-name"})
    assert updated.id == session.id
    assert Session.get_by_alias("new-name") == updated
    assert is_nil(Session.get_by_alias(session.alias))
    assert Character.get_by_session(updated.id) == [character]
  end

  @tag priority: :p1
  test "an ambiguous legacy alias never selects an arbitrary campaign" do
    first = session_fixture(%{alias: "shared"})
    # Simulate a pre-existing duplicate without going through the new write guard.
    second = session_fixture()
    second = Repo.update!(Ecto.Changeset.change(second, alias: "shared"))
    assert is_nil(Session.get_by_alias("shared"))
    assert Session.get(first.id) == first
    assert Session.get(second.id).alias == "shared"
    assert {:ok, _} = edit_session(second, %{alias: "separate"})
    assert Session.get_by_alias("shared") == first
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
    assert {:ok, _} = delete_character(player)

    assert {:error, _} = edit_character(player, %{character_name: "Fox"})
    assert {:error, _} = change_hp(player, -5)
    assert Character.get_by_session(session.id) == [peer]
  end

  @tag priority: :p1
  test "browser params start at full HP, while explicit starting HP is preserved" do
    session = session_fixture()
    params = Map.new(character_attrs(session), fn {k, v} -> {to_string(k), to_string(v)} end)

    assert {:ok, %Character{character_current_hp: 12, character_max_hp: 12}} =
             Doodlex.PartyTracker.Table.create(session.id, %{gm: false}, params, nil)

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
    player = character_fixture(session_fixture())

    for {delta, expected} <- [{-5, 7}, {-10, 0}, {-1, 0}, {5, 5}, {10, 12}, {1, 12}] do
      case change_hp(player, delta) do
        {:ok, c} -> assert c.character_current_hp == expected
        {:error, "No HP change."} -> assert expected in [0, 12]
      end

      assert Character.get(player.id).character_current_hp == expected
    end
  end

  @tag priority: :p0
  test "edits and deletes affect only the selected character" do
    first = session_fixture()
    other = session_fixture()
    player = character_fixture(first, %{character_current_hp: 6})
    peer = character_fixture(other)

    assert {:ok, edited} = edit_character(player, %{character_name: "River"})
    assert edited.character_current_hp == 6
    assert Character.get_by_session(first.id) == [edited]
    assert {:ok, _} = delete_character(player)
    assert is_nil(Character.get(player.id))
    assert Character.get_by_session(first.id) == []
    assert Character.get_by_session(other.id) == [peer]
    assert {:error, _} = delete_character(player)
  end

  @tag priority: :p1
  test "duplicate creates and renames fail without changing either session" do
    first = session_fixture()
    second = session_fixture()

    assert {:error, rejected} =
             Session.create(%{name: "Other", description: "Test", alias: first.alias})

    assert errors_on(rejected).alias == ["has already been taken"]
    assert {:error, rejected} = edit_session(second, %{alias: first.alias})
    assert errors_on(rejected).alias == ["has already been taken"]
    assert Session.get_by_alias(first.alias) == first
    assert Session.get_by_alias(second.alias) == second
  end

  @tag priority: :p0
  test "changing max HP clamps excess health without healing on an increase" do
    player = character_fixture(session_fixture())
    assert {:ok, %{character_current_hp: 8}} = edit_character(player, %{character_max_hp: 8})
    assert Character.get(player.id).character_current_hp == 8

    assert {:ok, %{character_current_hp: 8}} =
             edit_character(Character.get(player.id), %{character_max_hp: 20})
  end

  @tag priority: :p0
  test "concurrent damage keeps every point and returns each persisted total" do
    player = character_fixture(session_fixture())
    results = for _ <- 1..8, do: Task.async(fn -> change_hp(player, -1) end)
    totals = Enum.map(Task.await_many(results), fn {:ok, c} -> c.character_current_hp end)
    assert Enum.sort(totals) == Enum.to_list(4..11)
    assert Character.get(player.id).character_current_hp == 4
  end
end
