defmodule DoodlexWeb.PartyTracker.Play do
  @moduledoc "Common session lifecycle and scoped events for the roster and character page."
  import Phoenix.LiveView
  import Phoenix.Component
  alias Doodlex.PartyTracker.{Session, Character, Sheet, Table, Events}
  alias DoodlexWeb.{Endpoint, PartyPresence}

  @grant_lifetime 12 * 60 * 60

  def actor(socket, id) do
    token = (get_connect_params(socket) || %{})["party_grant"]
    token = if is_binary(token), do: token

    keys =
      case Phoenix.Token.decrypt(Endpoint, "party:#{id}", token, max_age: @grant_lifetime) do
        {:ok, keys} when is_map(keys) -> keys
        _ -> %{}
      end

    %{gm: match?(%{super_user: true}, socket.assigns.current_user), keys: keys}
  end

  def grant(%{assigns: %{session: %{mode: mode}}} = socket, _) when mode != "protected",
    do: socket

  def grant(socket, %{pin_hash: nil}), do: socket

  def grant(socket, c) do
    actor = socket.assigns.actor
    now = System.system_time(:second)

    keys =
      actor.keys
      |> Map.reject(fn {_, {_, expires}} -> expires <= now end)
      |> Map.put(c.id, {c.pin_hash, now + @grant_lifetime})

    token = Phoenix.Token.encrypt(Endpoint, "party:#{c.session_id}", keys)

    socket
    |> assign(actor: %{actor | keys: keys})
    |> push_event("party-grant", %{id: c.session_id, token: token})
  end

  def mount(%{"session_id" => id} = p, _session, socket) do
    id = String.downcase(id)
    if connected?(socket), do: Events.subscribe(id)
    c = if p["id"], do: Character.get(p["id"])

    if Session.get(id) && (is_nil(p["id"]) or match?(%{session_id: ^id}, c)) do
      key = Ecto.UUID.generate()
      topic = "players:#{id}"

      if connected?(socket) do
        Endpoint.subscribe(topic)
        name = get_connect_params(socket)["party_name"]

        name =
          if Sheet.text?(name, 40) and name != "",
            do: name,
            else: "Guest " <> String.slice(key, 0, 4)

        PartyPresence.track(self(), topic, key, %{name: name})
      end

      {:ok,
       socket
       |> assign(
         sid: id,
         cid: c && c.id,
         path: "/party-tracker/session/#{id}",
         topic: topic,
         key: key,
         actor: actor(socket, id),
         notice: nil,
         draft: nil,
         bio_draft: nil,
         expanded: MapSet.new()
       )
       |> online()
       |> refresh()}
    else
      {:ok, redirect(socket, to: "/party-tracker")}
    end
  end

  defp online(socket) do
    names =
      PartyPresence.list(socket.assigns.topic)
      |> Enum.flat_map(fn {_, v} -> Enum.map(v.metas, & &1.name) end)

    assign(socket, online: Enum.sort(names))
  end

  defp refresh(socket) do
    %{sid: id, cid: cid, path: path} = socket.assigns
    s = Session.get(id)
    chars = if cid, do: [], else: Table.order(Character.get_by_session(id))
    c = if cid, do: Character.get(cid)

    if cid && is_nil(c),
      do: redirect(socket, to: path),
      else:
        assign(socket,
          session: s,
          characters: chars,
          character: c,
          bin: if(cid, do: [], else: Table.bin(id))
        )
  end

  def handle_info(%{event: "presence_diff"}, socket), do: {:noreply, online(socket)}
  # Character mutations also add to roster history. A deletion can move the turn
  # to a different character, so every detail needs the new board in that case.
  def handle_info({:party, kind, sid, changed}, %{assigns: %{sid: sid, cid: cid}} = socket) do
    socket =
      cond do
        is_nil(cid) ->
          socket = assign(socket, session: Session.get(sid))
          if changed, do: refresh_card(socket, sid, changed), else: socket

        # A restore can commit before the queued deletion is handled. The row
        # may be active again even though the turn advanced during deletion.
        changed == cid and kind in [:character_deleted, :character_restored] ->
          refresh(socket)

        changed == cid ->
          case Character.get(cid) do
            nil -> redirect(socket, to: socket.assigns.path)
            c -> assign(socket, character: c)
          end

        kind in [:session_updated, :combat_updated, :character_deleted] ->
          assign(socket, session: Session.get(sid))

        true ->
          socket
      end

    {:noreply, socket}
  end

  defp refresh_card(socket, sid, id) do
    row = Table.lookup(sid, id)
    active = Enum.reject(socket.assigns.characters, &(&1.id == id))
    bin = Enum.reject(socket.assigns.bin, &(&1.id == id))

    case row do
      nil -> assign(socket, characters: active, bin: bin)
      %{deleted: true} -> assign(socket, characters: active, bin: [row | bin])
      _ -> assign(socket, characters: Table.order([row | active]), bin: bin)
    end
  end

  def handle_event(event, p, socket) do
    a = socket.assigns
    cid = a.cid || p["id"] || p["_id"]

    result =
      case event do
        "draft-bio" ->
          assign(socket, bio_draft: Map.take(p, ~w(notes background revision)))

        "discard-bio" ->
          assign(socket, bio_draft: nil) |> refresh()

        "draft" ->
          assign(socket, draft: Map.take(p, ~w(notes objectives reminders revision)))

        "discard-draft" ->
          assign(socket, draft: nil) |> refresh()

        "nickname" ->
          if Sheet.text?(p["name"], 40) and String.trim(p["name"]) != "" do
            name = String.trim(p["name"])
            PartyPresence.update(self(), a.topic, a.key, %{name: name})
            push_event(socket, "party-name", %{id: a.sid, name: name})
          else
            socket
          end

        "toggle" ->
          expanded = MapSet.symmetric_difference(a.expanded, MapSet.new([cid]))
          assign(socket, expanded: expanded)

        "unlock" ->
          case Table.unlock(a.sid, cid, p["pin"]) do
            {:ok, c} -> grant(socket, c)
            error -> error
          end

        "export" when not is_nil(a.cid) ->
          push_event(socket, "party-export", %{json: Sheet.export(a.character)})

        "import" ->
          with {:ok, attrs, sheet} <- Sheet.import_json(p["json"]),
               {:ok, c} <- Table.create(a.sid, a.actor, attrs, p["pin"], sheet) do
            grant(socket, c)
          end

        "update-hp" ->
          with {:ok, n} <- Sheet.number(p["update"] || p["value"], -10..10) do
            Table.character(a.sid, cid, a.actor, "hp", %{
              "kind" => if(n < 0, do: "damage", else: "heal"),
              "amount" => to_string(abs(n))
            })
          end

        name
        when name in ~w(hp undo initiative save condition bio counter adjust release restore duplicate delete) ->
          Table.character(a.sid, cid, a.actor, name, p)

        name when name in ~w(next end journal inventory) ->
          Table.board(a.sid, a.actor, name, p)

        name when name in ~w(mode archive unarchive copy) ->
          Table.manage(a.sid, a.actor, name, p)

        _ ->
          :error
      end

    case result do
      {:ok, result_session} when event == "journal" ->
        {:noreply, assign(socket, draft: nil, session: result_session, notice: nil)}

      {:ok, c} when event == "bio" and not is_nil(a.cid) ->
        {:noreply, assign(socket, character: c, bio_draft: nil, notice: nil)}

      {:ok, s} when event == "copy" ->
        {:noreply, redirect(socket, to: "/party-tracker/session/#{s.id}")}

      {:ok, c} when event == "duplicate" ->
        {:noreply, grant(socket, c) |> assign(notice: "Copy added to roster.")}

      {:ok, _} ->
        {:noreply, assign(socket, notice: nil)}

      %Phoenix.LiveView.Socket{} = next ->
        {:noreply, assign(next, notice: nil)}

      {:error, msg} when is_binary(msg) ->
        {:noreply, assign(socket, notice: msg)}

      _ ->
        {:noreply, assign(socket, notice: "Check the values and try again.")}
    end
  end
end
