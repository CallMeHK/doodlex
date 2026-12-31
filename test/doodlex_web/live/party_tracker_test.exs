defmodule DoodlexWeb.PartyTrackerTest do
  use DoodlexWeb.ConnCase

  import Phoenix.LiveViewTest
  import Doodlex.AccountsFixtures
  import Doodlex.PartyTrackerFixtures
  alias Doodlex.PartyTracker.{Character, Session, Table}

  @tag priority: :p3
  test "a detail page catches up when its active character is deleted and restored before delivery",
       %{conn: conn} do
    session = session_fixture()
    active = character_fixture(session)
    next = character_fixture(session, %{character_name: "Fern"})
    actor = %{gm: false, keys: %{}}
    {:ok, _} = Table.board(session.id, actor, "next", %{})
    path = "/party-tracker/session/#{session.id}/character/#{active.id}"
    {:ok, detail, _} = live(conn, path)
    assert has_element?(detail, "mark", "Your turn")

    # Queue both real PubSub events before the detail can read either change.
    :ok = :sys.suspend(detail.pid)

    try do
      {:ok, _} = delete_character(active)
      {:ok, _} = Table.character(session.id, active.id, actor, "restore", %{})
    after
      :sys.resume(detail.pid)
    end

    assert Session.get(session.id).board["turn"] == next.id
    assert has_element?(detail, ".char-header h2", active.character_name)
    refute has_element?(detail, "mark", "Your turn")
  end

  @tag priority: :p0
  test "PIN forms cannot fall back to a GET before LiveView connects", %{conn: conn} do
    s = session_fixture()
    c = character_fixture(s)

    {:ok, _} =
      Doodlex.PartyTracker.Table.manage(s.id, %{gm: true}, "mode", %{"mode" => "protected"})

    path = "/party-tracker/session/#{s.id}"

    for {suffix, selectors} <- [
          {"", ["form[phx-submit=unlock]", "#import-character"]},
          {"/character/#{c.id}", ["form[phx-submit=unlock]"]},
          {"/character/create", ["#character_form"]}
        ] do
      html = conn |> get(path <> suffix) |> html_response(200) |> LazyHTML.from_document()

      for selector <- selectors do
        assert ["pin"] =
                 html
                 |> LazyHTML.query(selector <> "[method=post] input[name=pin]")
                 |> LazyHTML.attribute("name")
      end
    end
  end

  @tag priority: :p1
  test "uppercase invitations use the canonical roster and character topics", %{conn: conn} do
    s = session_fixture()
    c = character_fixture(s)
    path = "/party-tracker/session/#{String.upcase(s.id)}"
    {:ok, roster, _} = live(conn, path)
    {:ok, detail, _} = live(conn, "#{path}/character/#{c.id}")
    assert {:ok, _, _} = live(conn, "#{path}/character/edit/#{c.id}")
    {:ok, _} = change_hp(c, -5)
    assert has_element?(roster, ".hp", "7 / 12")
    assert has_element?(detail, ".hp", "7 / 12")
  end

  @tag priority: :p0
  test "unlocking a second sheet does not renew an expired grant", %{conn: conn} do
    s = session_fixture()
    first = character_fixture(s)
    second = character_fixture(s, %{character_name: "Fern"})

    {:ok, _} =
      Doodlex.PartyTracker.Table.manage(s.id, %{gm: true}, "mode", %{"mode" => "protected"})

    {:ok, claimed} = Doodlex.PartyTracker.Table.unlock(s.id, first.id, "2233")
    salt = "party:#{s.id}"
    expired = %{first.id => {claimed.pin_hash, System.system_time(:second) - 1}}
    token = Phoenix.Token.encrypt(DoodlexWeb.Endpoint, salt, expired)

    {:ok, roster, _} =
      live(put_connect_params(conn, %{"party_grant" => token}), "/party-tracker/session/#{s.id}")

    render_click(roster, "update-hp", %{"id" => to_string(first.id), "update" => "-1"})
    assert Character.get(first.id).character_current_hp == 12
    render_submit(roster, "unlock", %{"_id" => to_string(second.id), "pin" => "3322"})
    assert_push_event(roster, "party-grant", %{token: renewed})
    assert {:ok, keys} = Phoenix.Token.decrypt(DoodlexWeb.Endpoint, salt, renewed, max_age: 60)
    refute Map.has_key?(keys, first.id)
    assert Map.has_key?(keys, second.id)
  end

  @tag priority: :p1
  test "concurrent journal saves preserve the first write and the other player's draft", %{
    conn: conn
  } do
    s = session_fixture()
    path = "/party-tracker/session/#{s.id}"
    {:ok, first, _} = live(conn, path)
    {:ok, second, _} = live(conn, path)

    stale = %{
      "revision" => "0",
      "notes" => "Keep my draft",
      "objectives" => "",
      "reminders" => ""
    }

    render_change(second, "draft", stale)
    render_submit(first, "journal", %{stale | "notes" => "", "objectives" => "Reach the ford"})
    assert has_element?(second, "#party-journal textarea[name=notes]", "Keep my draft")
    assert has_element?(second, "#party-journal button[disabled]")
    render_submit(second, "journal", stale)
    assert Session.get(s.id).board["objectives"] == "Reach the ford"
    assert Session.get(s.id).board["notes"] == ""
    render_click(second, "discard-draft")
    assert has_element?(second, "#party-journal textarea[name=objectives]", "Reach the ford")
  end

  @tag priority: :p2
  test "query IDs do not change a roster into a detail page", %{conn: conn} do
    s = session_fixture()
    c = character_fixture(s)

    for id <- [c.id, "invalid"] do
      {:ok, roster, _} = live(conn, "/party-tracker/session/#{s.id}?id=#{id}")
      assert has_element?(roster, ".character-card", c.character_name)
    end
  end

  @tag priority: :p0
  test "only a superuser can manage sessions", %{conn: conn} do
    session = session_fixture()
    player = log_in_user(conn, user_fixture())
    gm = log_in_user(conn, super_user_fixture())

    for path <- [
          "/party-tracker/session/all",
          "/party-tracker/session/create",
          "/party-tracker/session/#{session.id}/edit"
        ] do
      assert redirected_to(get(conn, path)) == "/"
      assert redirected_to(get(player, path)) == "/"
      assert {:ok, _view, _html} = live(gm, path)
    end
  end

  @tag priority: :p1
  test "shared links expose only this roster, without admin controls", %{conn: conn} do
    session = session_fixture()
    character_fixture(session)
    character_fixture(session_fixture(), %{character_name: "Hidden guest"})

    {:ok, roster, _} = live(conn, "/party-tracker/session/#{session.id}")
    assert has_element?(roster, ".character-card", "Pip")
    refute has_element?(roster, ".character-card", "Hidden guest")
    refute has_element?(roster, "a", "Edit Session")
    assert has_element?(roster, "a", "Create Character")
  end

  @tag priority: :p0
  test "view and edit links require the character to belong to the session", %{conn: conn} do
    session = session_fixture()
    character = character_fixture(session_fixture())
    path = "/party-tracker/session/#{session.id}/character"

    for url <- ["#{path}/#{character.id}", "#{path}/edit/#{character.id}"] do
      assert {:error, {:redirect, %{to: "/party-tracker"}}} = live(conn, url)
    end
  end

  @tag priority: :p0
  test "a roster cannot change another session's HP", %{conn: conn} do
    session = session_fixture()
    other = character_fixture(session_fixture())
    {:ok, roster, _} = live(conn, "/party-tracker/session/#{session.id}")
    render_click(roster, "update-hp", %{"id" => to_string(other.id), "update" => "-5"})
    assert Character.get(other.id).character_current_hp == 12
  end

  @tag priority: :p2
  test "missing and malformed session links return to the tracker", %{conn: conn} do
    gm = log_in_user(conn, super_user_fixture())

    for id <- [Ecto.UUID.generate(), "bad-link"] do
      path = "/party-tracker/session/#{id}"

      for {visitor, url} <- [
            {conn, path},
            {conn, "#{path}/character/create"},
            {gm, "#{path}/edit"}
          ] do
        assert {:error, {:redirect, %{to: "/party-tracker"}}} = live(visitor, url)
      end
    end
  end

  @tag priority: :p2
  test "deleted and invalid character links return to the tracker", %{conn: conn} do
    session = session_fixture()
    player = character_fixture(session)
    assert {:ok, _} = delete_character(player)
    path = "/party-tracker/session/#{session.id}/character"

    for id <- [player.id, "bad-link", "99999999999999999999"],
        url <- ["#{path}/#{id}", "#{path}/edit/#{id}"] do
      assert {:error, {:redirect, %{to: "/party-tracker"}}} = live(conn, url)
    end
  end

  @tag priority: :p1
  test "character details refresh edits and ignore other characters", %{conn: conn} do
    session = session_fixture()
    player = character_fixture(session)
    peer = character_fixture(session, %{character_name: "Fern"})
    path = "/party-tracker/session/#{session.id}/character/#{player.id}"
    {:ok, detail, _} = live(conn, path)

    assert {:ok, _} = change_hp(peer, -5)
    assert has_element?(detail, ".hp", "12 / 12")
    assert {:ok, _} = edit_character(player, %{character_max_hp: 9, character_name: "Ash"})
    assert has_element?(detail, ".char-header h2", "Ash")
    assert has_element?(detail, ".hp", "9 / 9")
  end

  @tag priority: :p1
  test "an open character view recovers if a second player deletes it", %{conn: conn} do
    session = session_fixture()
    player = character_fixture(session)
    roster = "/party-tracker/session/#{session.id}"
    {:ok, detail, _} = live(conn, "#{roster}/character/#{player.id}")
    assert {:ok, _} = delete_character(player)
    assert_redirect(detail, roster)
    refute Character.get(player.id)
  end

  @tag priority: :p2
  test "malformed HP inputs leave both views usable and preserve HP", %{conn: conn} do
    session = session_fixture()
    player = character_fixture(session)
    path = "/party-tracker/session/#{session.id}"
    {:ok, roster, _} = live(conn, path)
    {:ok, detail, _} = live(conn, "#{path}/character/#{player.id}")

    for delta <- ["", "-5hp"] do
      render_click(roster, "update-hp", %{"id" => to_string(player.id), "update" => delta})
      render_click(detail, "update-hp", %{"value" => delta})
    end

    assert has_element?(roster, ".hp", "12 / 12")
    assert has_element?(detail, ".hp", "12 / 12")
    assert Character.get(player.id) == player
  end

  @tag priority: :p1
  test "an edit validates the submitted values and keeps the original session and HP", %{
    conn: conn
  } do
    session = session_fixture()
    player = character_fixture(session, %{character_current_hp: 4})
    path = "/party-tracker/session/#{session.id}/character"
    {:ok, editor, _} = live(conn, "#{path}/edit/#{player.id}")

    fields =
      character_attrs(session)
      |> Map.delete(:session_id)
      |> Map.new(fn {key, value} -> {to_string(key), to_string(value)} end)

    # The form was valid at mount. An invalid submit must not rely on that state.
    invalid = Map.put(fields, "character_max_hp", "")

    assert render_submit(editor, "edit_character_form", %{"character_form" => invalid}) =~
             "Must fill out all fields"

    assert Character.get(player.id) == player

    edited =
      Map.merge(fields, %{
        "character_name" => "Fox",
        "session_id" => session_fixture().id,
        "character_current_hp" => "12"
      })

    render_submit(editor, "edit_character_form", %{"character_form" => edited})
    assert_redirect(editor, "#{path}/#{player.id}")
    saved = Character.get(player.id)
    assert saved.character_name == "Fox"
    assert saved.session_id == session.id
    assert saved.character_current_hp == 4
  end

  @tag priority: :p1
  test "GM links lead to existing actions and character cells match their headings", %{conn: conn} do
    gm = log_in_user(conn, super_user_fixture())
    player = character_fixture(session_fixture())
    {:ok, home, _} = live(gm, "/party-tracker")
    refute has_element?(home, "a[href='/party-tracker/create-character']")
    refute has_element?(home, "a[href='/party-tracker/join-session']")
    assert has_element?(home, "a[href='/party-tracker/session/create']")
    {:ok, all, _} = live(gm, "/party-tracker/session/all")
    assert has_element?(all, "#characters tbody th", to_string(player.id))
    assert has_element?(all, "#characters tbody td:nth-child(2)", player.character_name)
  end

  @tag priority: :p1
  test "create and edit validate submitted fields independently of the previous form", %{
    conn: conn
  } do
    gm = log_in_user(conn, super_user_fixture())
    existing = session_fixture()
    {:ok, creator, _} = live(gm, "/party-tracker/session/create")
    fields = %{"alias" => existing.alias, "name" => "Reef", "description" => "Dive"}

    assert render_submit(creator, "submit_session_form", %{"session_form" => fields}) =~
             "already in use"

    fields = Map.put(fields, "alias", "reef")
    render_submit(creator, "submit_session_form", %{"session_form" => fields})
    session = Session.get_by_alias("reef")
    path = "/party-tracker/session/#{session.id}"
    assert_redirect(creator, path)
    {:ok, editor, _} = live(gm, path <> "/edit")
    blank = %{"session_form" => Map.put(fields, "name", "")}
    assert render_submit(editor, "edit_session_form", blank) =~ "Must fill out all fields"
    assert Session.get(session.id).name == "Reef"

    render_submit(editor, "edit_session_form", %{"session_form" => Map.put(fields, "name", "Sea")})

    assert_redirect(editor, path)
    assert Session.get(session.id).name == "Sea"
  end

  @tag priority: :p1
  test "joining validates the alias on submit even without a change event", %{conn: conn} do
    session = session_fixture()
    {:ok, view, _} = live(conn, "/party-tracker")
    render_change(view, "change_alias_form", %{"alias_form" => %{"alias" => "old"}})

    assert render_submit(view, "submit_alias_form", %{"alias_form" => %{"alias" => " "}}) =~
             "No alias provided"

    render_submit(view, "submit_alias_form", %{"alias_form" => %{"alias" => session.alias}})
    assert_redirect(view, "/party-tracker/session/#{session.id}")
  end

  @tag priority: :p0
  test "a live guest editor and forged roster events cannot bypass a change to spectator", %{
    conn: conn
  } do
    s = session_fixture()
    c = character_fixture(s)
    path = "/party-tracker/session/#{s.id}"
    {:ok, roster, _} = live(conn, path)
    {:ok, editor, _} = live(conn, "#{path}/character/edit/#{c.id}")
    gm = log_in_user(conn, super_user_fixture())
    {:ok, admin, _} = live(gm, path)
    render_submit(admin, "mode", %{"mode" => "spectator"})
    refute has_element?(roster, "button", "HP & combat")

    assert_redirect(editor, path)
    assert {:error, _} = edit_character(c, %{character_name: "Modified"})
    render_click(roster, "mode", %{"mode" => "open"})
    render_click(roster, "update-hp", %{"id" => to_string(c.id), "update" => "-1"})
    render_click(roster, "delete", %{"id" => to_string(c.id)})
    render_submit(roster, "import", %{"json" => Doodlex.PartyTracker.Sheet.export(c)})
    assert Session.get(s.id).mode == "spectator"
    assert Character.get_by_session(s.id) == [c]
  end

  @tag priority: :p1
  test "notes use POST before connection and a stale draft cannot overwrite newer text", %{
    conn: conn
  } do
    s = session_fixture()
    c = character_fixture(s)
    path = "/party-tracker/session/#{s.id}/character/#{c.id}"
    html = conn |> get(path) |> html_response(200) |> LazyHTML.from_document()

    assert ["background", "notes"] =
             html
             |> LazyHTML.query("form[phx-submit=bio][method=post] textarea")
             |> LazyHTML.attribute("name")

    {:ok, first, _} = live(conn, path)
    {:ok, second, _} = live(conn, path)

    stale = %{
      "revision" => Doodlex.PartyTracker.Revision.of(%{}),
      "notes" => "draft",
      "background" => ""
    }

    render_change(second, "draft-bio", stale)
    render_submit(first, "bio", %{stale | "background" => "Sage", "notes" => ""})
    assert has_element?(second, "#character-notes textarea[name=notes]", "draft")
    assert has_element?(second, "#character-notes [role=alert]", "Sage")
    render_submit(second, "bio", stale)
    assert Character.get(c.id).sheet["background"] == "Sage"
    render_click(second, "discard-bio")
    assert has_element?(second, "textarea[name=background]", "Sage")
  end

  @tag priority: :p1
  test "profile editors refresh until dirty and reject stale submits without conflicting on HP",
       %{conn: conn} do
    s = session_fixture()
    c = character_fixture(s)
    path = "/party-tracker/session/#{s.id}/character/edit/#{c.id}"
    {:ok, clean, _} = live(conn, path)
    {:ok, dirty, _} = live(conn, path)

    fields =
      character_attrs(s, %{character_name: "Unfinished"})
      |> Map.new(fn {k, v} -> {to_string(k), to_string(v)} end)

    render_change(dirty, "change_character_form", %{"character_form" => fields})
    {:ok, _} = change_hp(c, -2)
    refute has_element?(dirty, "[role=alert]")
    {:ok, _} = edit_character(c, %{character_ac: 18})
    assert has_element?(clean, "input[value='18']")
    assert has_element?(dirty, "input[value=Unfinished]")
    assert has_element?(dirty, "[role=alert]", "Another player")
    render_submit(dirty, "edit_character_form", %{"character_form" => fields})

    assert %{character_name: "Pip", character_ac: 18, character_current_hp: 10} =
             Character.get(c.id)

    render_click(dirty, "reload-editor")
    assert has_element?(dirty, "input[value='18']")
  end

  @tag priority: :p1
  test "GM index and editors follow session metadata, roster membership and archival", %{
    conn: conn
  } do
    gm = log_in_user(conn, super_user_fixture())
    {:ok, index, _} = live(gm, "/party-tracker/session/all")
    s = session_fixture()
    path = "/party-tracker/session/#{s.id}"
    {:ok, editor, _} = live(gm, path <> "/edit")
    {:ok, creator, _} = live(conn, path <> "/character/create")
    c = character_fixture(s)
    assert has_element?(index, "#characters td", "Pip")
    {:ok, c} = edit_character(c, %{character_name: "Ash"})
    assert has_element?(index, "#characters td", "Ash")
    {:ok, _} = delete_character(c)
    refute has_element?(index, "#characters td", "Ash")
    {:ok, _} = Doodlex.PartyTracker.Table.character(s.id, c.id, %{gm: true}, "restore", %{})
    assert has_element?(index, "#characters td", "Ash")
    {:ok, s} = edit_session(s, %{alias: "cove"})
    assert has_element?(editor, "input[value=cove]")
    fields = %{"session_form" => %{"name" => "Draft", "description" => "Town", "alias" => "cove"}}
    render_change(editor, "change_session_form", fields)
    {:ok, _} = edit_session(s, %{name: "Bay"})
    assert has_element?(editor, "[role=alert]", "Another player")
    render_submit(editor, "edit_session_form", fields)
    assert Session.get(s.id).name == "Bay"
    assert has_element?(index, "#sessions th", "Bay")
    {:ok, _} = Doodlex.PartyTracker.Table.manage(s.id, %{gm: true}, "archive", %{})
    assert_redirect(creator, path)
    assert_redirect(editor, "/party-tracker/session/all")
    refute has_element?(index, "#characters td", "Ash")
    assert has_element?(index, "details a", "Bay")
  end
end
