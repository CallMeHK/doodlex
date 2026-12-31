defmodule Doodlex.TableTest do
  use Doodlex.DataCase
  import Doodlex.PartyTrackerFixtures
  alias Doodlex.PartyTracker.{Session, Character, Sheet, Table}
  @gm %{gm: true, keys: %{}}
  @guest %{gm: false, keys: %{}}
  setup do
    s = session_fixture()
    %{s: s, c: character_fixture(s)}
  end

  defp act(c, action, p), do: Table.character(c.session_id, c.id, @guest, action, p)
  defp hp(c, kind, n), do: act(c, "hp", %{"kind" => kind, "amount" => to_string(n)})
  defp mode(s, name), do: Table.manage(s.id, @gm, "mode", %{"mode" => name})

  @tag priority: :p0
  test "claims bind the PIN to one sheet and GM resets revoke older grants", %{s: s, c: c} do
    assert {:error, _} = Table.manage(s.id, @guest, "mode", %{"mode" => "protected"})
    assert {:ok, _} = mode(s, "protected")
    assert {:error, _} = hp(c, "damage", 5)
    assert {:error, _} = Table.unlock(s.id, c.id, "x")
    assert {:ok, claimed} = Table.unlock(s.id, c.id, "0101")
    assert Bcrypt.verify_pass("0101", claimed.pin_hash)
    assert {:error, _} = Table.unlock(s.id, c.id, "0101")
    player = %{gm: false, keys: %{c.id => {claimed.pin_hash, System.system_time(:second) + 60}}}
    assert {:ok, _} = Table.character(s.id, c.id, player, "condition", %{"name" => "Prone"})
    assert {:error, _} = Table.character(s.id, character_fixture(s).id, player, "delete", %{})
    assert {:ok, _} = Table.character(s.id, c.id, @gm, "release", %{})
    assert {:error, _} = Table.character(s.id, c.id, player, "delete", %{})
  end

  @tag priority: :p0
  test "scope, GM access, spectator and archive are enforced at write time", %{s: s, c: c} do
    assert {:error, _} = Table.character(session_fixture().id, c.id, @gm, "delete", %{})

    for role <- ["gm", "spectator"] do
      {:ok, _} = mode(s, role)
      assert {:error, _} = act(c, "delete", %{})
      assert {:error, _} = Table.create(s.id, @guest, character_attrs(s), nil)
      assert {:error, _} = Table.board(s.id, @guest, "next", %{})
      assert {:ok, _} = Table.character(s.id, c.id, @gm, "initiative", %{"score" => "9"})
    end

    assert {:error, _} =
             Table.board(s.id, @guest, "inventory", %{"item" => "Gold", "quantity" => "2"})

    {:ok, _} = Table.manage(s.id, @gm, "archive", %{})
    assert {:error, _} = edit_session(s, %{name: "Renamed"})
    assert {:error, _} = Table.character(s.id, c.id, @gm, "delete", %{})
    assert {:error, _} = Table.board(s.id, @gm, "next", %{})
    {:ok, restored} = Table.manage(s.id, @gm, "unarchive", %{})
    assert length(restored.board["history"]) == 3
  end

  @tag priority: :p1
  test "temporary HP absorbs damage first, healing clears saves, undo restores them", %{c: c} do
    assert {:ok, _} = hp(c, "temporary", 8)
    assert {:error, _} = hp(c, "temporary", 5)
    assert {:ok, %{character_current_hp: 10}} = hp(c, "damage", 10)
    assert {:ok, %{sheet: %{"temp" => 8}, character_current_hp: 12}} = act(c, "undo", %{})
    assert {:error, _} = act(c, "undo", %{})
    assert {:ok, %{character_current_hp: 0}} = hp(c, "damage", 50)
    for _ <- 1..3, do: assert({:ok, _} = act(c, "save", %{"mark" => "successes"}))
    assert {:error, _} = act(c, "save", %{"mark" => "failures"})
    {:ok, healed} = hp(c, "heal", 19)
    refute healed.sheet["successes"]
    assert {:ok, %{sheet: %{"successes" => 3}, character_current_hp: 0}} = act(c, "undo", %{})
    assert {:ok, _} = act(c, "save", %{"mark" => "reset"})
    assert {:error, _} = hp(c, "damage", "-3")
  end

  @tag priority: :p1
  test "initiative order, round boundaries, deletion and recovery", %{s: s, c: c} do
    fast = character_fixture(s, %{character_name: "Swift"})
    {:ok, _} = act(fast, "initiative", %{"score" => "15"})

    for {id, round} <- [{fast.id, 1}, {c.id, 1}, {fast.id, 2}] do
      {:ok, next} = Table.board(s.id, @guest, "next", %{})
      assert next.board["turn"] == id and next.board["round"] == round
    end

    {:ok, _} = act(fast, "delete", %{})
    assert Session.get(s.id).board["turn"] == c.id
    refute Character.get(fast.id)
    assert {:error, _} = hp(fast, "damage", 1)
    {:ok, _} = act(fast, "restore", %{})
    assert Character.get(fast.id).sheet["initiative"] == 15
    {:ok, ended} = Table.board(s.id, @guest, "end", %{})
    refute ended.board["round"]
  end

  @tag priority: :p1
  test "removing the active combatant advances to its successor and wraps only at the end", %{
    s: s,
    c: first
  } do
    middle = character_fixture(s, %{character_name: "Middle"})
    last = character_fixture(s, %{character_name: "Last"})
    for _ <- 1..2, do: Table.board(s.id, @guest, "next", %{})
    {:ok, _} = act(middle, "delete", %{})
    board = Session.get(s.id).board
    assert board["turn"] == last.id and board["round"] == 1
    {:ok, _} = act(last, "delete", %{})
    board = Session.get(s.id).board
    assert board["turn"] == first.id and board["round"] == 2
    {:ok, _} = act(first, "delete", %{})
    refute Session.get(s.id).board["round"]
  end

  @tag priority: :p1
  test "character transfers omit grants and undo, copies isolate history and roster", %{
    s: s,
    c: c
  } do
    {:ok, _} = act(c, "counter", %{"name" => "2", "type" => "spell", "limit" => "3"})
    {:ok, _} = act(c, "adjust", %{"name" => "Spell slots L2", "by" => "-1"})

    {:ok, _} =
      act(c, "bio", %{
        "revision" => Doodlex.PartyTracker.Revision.of(%{}),
        "background" => "Sage",
        "notes" => "A clue"
      })

    {:ok, _} = hp(c, "damage", 2)
    {:ok, copy} = act(c, "duplicate", %{})
    assert copy.sheet["counters"]["Spell slots L2"] == [2, 3]
    assert copy.character_current_hp == 10
    {:ok, _} = act(copy, "delete", %{})
    {:ok, _} = mode(s, "protected")
    {:ok, claimed} = Table.unlock(s.id, c.id, "2345")
    json = Sheet.export(claimed)
    refute json =~ "pin_hash"
    refute json =~ "undo"
    {:ok, attrs, sheet} = Sheet.import_json(json)
    other = session_fixture()

    {:ok, imported} =
      Table.create(other.id, @guest, Map.put(attrs, "session_id", s.id), nil, sheet)

    assert imported.session_id == other.id
    assert imported.sheet == copy.sheet
    {:ok, duplicate} = Table.manage(s.id, @gm, "copy", %{"alias" => "other"})
    assert duplicate.board == %{}
    assert [new] = Character.get_by_session(duplicate.id)
    assert new.id != c.id
    refute new.pin_hash
    assert {:error, _} = Table.manage(s.id, @gm, "copy", %{"alias" => "other"})
  end

  @tag priority: :p2
  test "malformed imports, oversized values and executable URLs are rejected", %{s: s, c: c} do
    for invalid <- [
          "{",
          String.duplicate("x", 200_001),
          Jason.encode!(%{version: 1, character: %{}, sheet: %{conditions: nil}})
        ] do
      assert {:error, _} = Sheet.import_json(invalid)
    end

    for invalid <- [
          %{character_picture: "javascript:alert(1)"},
          %{character_level: 999_999_999_999_999_999_999}
        ] do
      assert {:error, _} = Table.create(s.id, @guest, character_attrs(s, invalid), nil)
    end

    assert {:error, _} =
             act(c, "counter", %{"type" => "resource", "name" => "Ki", "limit" => "0"})
  end

  @tag priority: :p0
  test "only committed changes reach the matching campaign and index events exclude combat", %{
    s: s,
    c: c
  } do
    alias Doodlex.PartyTracker.Events
    other = character_fixture(session_fixture())
    Events.subscribe(s.id)
    assert {:ok, _} = change_hp(other, -1)
    assert {:error, _} = Table.character(s.id, other.id, @gm, "delete", %{})
    assert {:error, _} = change_hp(c, 1)
    refute_received {:party, _, _, _}

    Events.subscribe_index()
    sid = s.id
    cid = c.id
    assert {:ok, _} = change_hp(c, -2)
    assert_received {:party, :character_updated, ^sid, ^cid}
    refute_received {:party, _, _, _}
    assert {:ok, _} = edit_character(c, %{character_name: "River"})
    assert_received {:party, :profile_updated, ^sid, ^cid}
    assert_received {:party, :profile_updated, ^sid, ^cid}
    assert Character.get(cid).character_current_hp == 10
  end
end
