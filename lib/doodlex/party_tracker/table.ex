defmodule Doodlex.PartyTracker.Table do
  @moduledoc "Session-scoped writes. Recheck access after acquiring SQLite's writer lock."
  import Ecto.Query
  import Ecto.Changeset, only: [change: 2]
  alias Doodlex.Repo
  alias Doodlex.PartyTracker.{Session, Character, Sheet, Events, Revision}

  def gm?(%{gm: true}), do: true
  def gm?(_), do: false

  defp claimed?(%{pin_hash: hash}, {hash, expires}) when is_binary(hash),
    do: expires > System.system_time(:second)

  defp claimed?(_, _), do: false

  def editable?(s, c, a) do
    not s.archived and
      (gm?(a) or s.mode == "open" or
         (s.mode == "protected" and claimed?(c, a.keys[c.id])))
  end

  def create?(s, a), do: not s.archived and (gm?(a) or s.mode in ["open", "protected"])
  def shared?(s, a), do: not s.archived and (gm?(a) or s.mode == "open")
  def contribute?(s, a), do: not s.archived and (gm?(a) or s.mode in ["open", "gm", "protected"])
  def bin(id), do: Repo.all(from c in Character, where: c.session_id == ^id and c.deleted)

  def order(chars),
    do: Enum.sort_by(chars, fn c -> {-Map.get(c.sheet, "initiative", 0), c.id} end)

  defp write(id, fun) do
    result =
      Repo.transact(
        fn ->
          with %Session{} = s <- Session.get(id),
               {:ok, value, event} <- fun.(s) do
            {:ok, {value, event}}
          else
            {:error, msg} when is_binary(msg) -> {:error, msg}
            false -> {:error, "This action is unavailable. Check your access or refresh."}
            _ -> {:error, "Check the values and try again."}
          end
        end,
        mode: :immediate
      )

    case result do
      {:ok, {value, event}} ->
        # Copies belong to the newly created session.
        sid =
          case value do
            %Session{id: sid} -> sid
            %Character{session_id: sid} -> sid
          end

        Events.publish(sid, event)
        {:ok, value}

      error ->
        error
    end
  end

  defp record(s, board, msg) do
    entry = %{
      "time" => DateTime.utc_now(:second) |> DateTime.to_iso8601(),
      "round" => board["round"],
      "text" => msg
    }

    log = Enum.take([entry | Map.get(board, "history", [])], 100)
    Repo.update!(change(s, board: Map.put(board, "history", log)))
  end

  defp saved(s, c, msg, kind) do
    board =
      if c.deleted and s.board["turn"] == c.id do
        case Character.get_by_session(s.id) do
          [] ->
            Map.drop(s.board, ~w(turn round))

          remaining ->
            {:ok, next, _} = advance(s, order([c | remaining]))
            next
        end
      else
        s.board
      end

    record(s, board, "#{c.character_name} · #{msg}")
    {:ok, c, {kind, c.id}}
  end

  defp valid_pin?(pin),
    do: is_binary(pin) and byte_size(pin) in 4..8 and Regex.match?(~r/\A[0-9]+\z/, pin)

  defp find(s, id), do: lookup(s.id, id)

  def lookup(sid, id) do
    case Ecto.Type.cast(:integer, id) do
      {:ok, n} when n in 1..9_223_372_036_854_775_807 ->
        Repo.get_by(Character, session_id: sid, id: n)

      _ ->
        nil
    end
  end

  def unlock(id, cid, pin) do
    if valid_pin?(pin) do
      # Reserve one attempt per character before doing expensive bcrypt work.
      reserved =
        write(id, fn s ->
          now = System.system_time(:second)

          with true <- s.mode == "protected" and not s.archived,
               %Character{} = c <- find(s, cid),
               true <- c.pin_retry <= now do
            Repo.update!(change(c, pin_retry: now + 3))
            {:ok, c, nil}
          end
        end)

      case reserved do
        {:ok, %{pin_hash: nil, deleted: false} = c} ->
          hash = Bcrypt.hash_pwd_salt(pin)

          write(id, fn s ->
            with true <- s.mode == "protected" and not s.archived,
                 %{pin_hash: nil, deleted: false} = fresh <- find(s, c.id),
                 {:ok, updated} <- Repo.update(change(fresh, pin_hash: hash)) do
              {:ok, updated, {:claim_updated, c.id}}
            end
          end)

        {:ok, %{pin_hash: hash} = c} when is_binary(hash) ->
          if Bcrypt.verify_pass(pin, hash), do: {:ok, c}, else: {:error, "Incorrect PIN."}

        _ ->
          {:error, "Try again in a few seconds."}
      end
    else
      {:error, "Use 4–8 digits."}
    end
  end

  def create(id, a, attrs, pin, sheet \\ %{}) do
    hash =
      if valid_pin?(pin) and match?(%Session{mode: "protected", archived: false}, Session.get(id)),
        do: Bcrypt.hash_pwd_salt(pin)

    write(id, fn s ->
      with true <- create?(s, a),
           true <- s.mode != "protected" or gm?(a) or is_binary(hash),
           {:ok, c} <-
             Sheet.new(attrs, s.id, sheet, if(s.mode == "protected", do: hash)) |> Repo.insert() do
        saved(s, c, "joined the party", :character_created)
      end
    end)
  end

  def character(id, cid, a, action, params) do
    write(id, fn s ->
      with %Character{} = c <- find(s, cid),
           true <- editable?(s, c, a),
           true <- action == "release" or c.deleted == (action == "restore"),
           {:ok, updated, msg} <- modify(c, a, action, params) do
        kind =
          case action do
            "duplicate" -> :character_created
            "delete" -> :character_deleted
            "restore" -> :character_restored
            "edit" -> :profile_updated
            "release" -> :claim_updated
            _ -> :character_updated
          end

        saved(s, updated, msg, kind)
      end
    end)
  end

  defp modify(c, _a, "bio", params) do
    with :ok <- Revision.check(Revision.notes(c), params["revision"]) do
      apply_sheet(c, "bio", params)
    end
  end

  defp modify(c, _a, "edit", attrs) do
    with :ok <- Revision.check(Revision.profile(c), attrs[:revision]) do
      edit(c, Revision.profile(attrs))
    end
  end

  defp modify(c, _a, "duplicate", _) do
    attrs =
      Map.take(
        c,
        ~w(character_name character_class character_heritage character_level character_picture character_ac character_cdc character_current_hp character_max_hp)a
      )
      |> Map.put(:character_name, String.slice(c.character_name, 0, 90) <> " (copy)")

    with {:ok, copy} <-
           Sheet.new(attrs, c.session_id, Map.delete(c.sheet, "undo"), c.pin_hash)
           |> Repo.insert(),
         do: {:ok, copy, "duplicated character"}
  end

  defp modify(c, %{gm: true}, "release", _),
    do: {:ok, Repo.update!(change(c, pin_hash: nil, pin_retry: 0)), "cleared claim"}

  defp modify(c, _a, "restore", _), do: {:ok, Repo.update!(change(c, deleted: false)), "restored"}

  defp modify(c, _a, "delete", _),
    do: {:ok, Repo.update!(change(c, deleted: true)), "moved to recycle bin"}

  defp modify(c, _a, action, params), do: apply_sheet(c, action, params)

  defp edit(c, attrs) do
    cs = Character.changeset(c, attrs) |> Sheet.validate()

    cs =
      if Ecto.Changeset.changed?(cs, :character_max_hp),
        do: Ecto.Changeset.put_change(cs, :sheet, Map.delete(c.sheet, "undo")),
        else: cs

    with {:ok, updated} <- Repo.update(cs), do: {:ok, updated, "edited character"}
  end

  defp apply_sheet(c, action, params) do
    with {:ok, fields, msg} <- Sheet.apply_action(c, action, params),
         {:ok, updated} <- Repo.update(change(c, fields)),
         do: {:ok, updated, msg}
  end

  def board(id, a, action, params) do
    write(id, fn s ->
      allowed = if action in ["journal", "inventory"], do: contribute?(s, a), else: shared?(s, a)

      with true <- allowed,
           {:ok, b, msg} <- board_change(s, action, params) do
        kind =
          case action do
            "inventory" -> :inventory_updated
            "journal" -> :journal_updated
            _ -> :combat_updated
          end

        {:ok, record(s, b, msg), {kind, nil}}
      end
    end)
  end

  defp board_change(
         s,
         "journal",
         %{"notes" => notes, "objectives" => objectives, "reminders" => reminders} = p
       ) do
    revision = Map.get(s.board, "journal_revision", 0)

    cond do
      p["revision"] != to_string(revision) ->
        {:error, "The journal changed. Review the saved version before updating your draft."}

      Enum.all?([notes, objectives, reminders], &Sheet.text?(&1, 4000)) ->
        board =
          s.board
          |> Map.merge(Map.take(p, ~w(notes objectives reminders)))
          |> Map.put("journal_revision", revision + 1)

        {:ok, board, "Updated party journal"}

      true ->
        :error
    end
  end

  defp board_change(s, "inventory", %{"item" => item, "quantity" => q}) when is_binary(item) do
    inventory = Map.get(s.board, "inventory", %{})
    item = String.trim(item)

    with true <- item != "" and Sheet.text?(item, 80),
         {:ok, n} <- Sheet.number(q, 0..99_999_999),
         true <- map_size(inventory) < 100 or Map.has_key?(inventory, item) do
      next = if n == 0, do: Map.delete(inventory, item), else: Map.put(inventory, item, n)
      {:ok, Map.put(s.board, "inventory", next), "#{item} × #{n}"}
    end
  end

  defp board_change(s, "end", _), do: {:ok, Map.drop(s.board, ~w(turn round)), "Ended encounter"}

  defp board_change(s, "next", _) do
    advance(s, Character.get_by_session(s.id) |> order())
  end

  defp board_change(_, _, _), do: :error

  defp advance(s, list) do
    if list == [] do
      {:error, "Add a character first."}
    else
      i = Enum.find_index(list, &(&1.id == s.board["turn"]))
      next = if i, do: rem(i + 1, length(list)), else: 0
      round = if i && next == 0, do: s.board["round"] + 1, else: Map.get(s.board, "round", 1)
      c = Enum.at(list, next)

      {:ok, Map.merge(s.board, %{"turn" => c.id, "round" => round}),
       "#{c.character_name} takes the turn"}
    end
  end

  def manage(id, %{gm: true}, action, params) do
    write(id, fn s ->
      case {action, params} do
        {"mode", %{"mode" => mode}}
        when mode in ["open", "protected", "gm", "spectator"] and not s.archived ->
          {:ok, Repo.update!(change(s, mode: mode)), {:session_updated, nil}}

        {"archive", _} ->
          {:ok, Repo.update!(change(s, archived: true)), {:session_updated, nil}}

        {"unarchive", _} ->
          {:ok, Repo.update!(change(s, archived: false)), {:session_updated, nil}}

        {"copy", %{"alias" => name}} when is_binary(name) ->
          # Already inside the writer transaction. Returning a failed nested transaction
          # must not leave a partially copied roster.
          cs =
            Session.changeset(%Session{mode: s.mode}, %{
              name: s.name <> " (copy)",
              description: s.description,
              alias: name
            })
            |> Ecto.Changeset.unsafe_validate_unique(:alias, Repo)

          case Repo.insert(cs) do
            {:ok, copy} ->
              for c <- Character.get_by_session(s.id) do
                fields =
                  Map.drop(Map.from_struct(c), [
                    :__meta__,
                    :id,
                    :inserted_at,
                    :updated_at,
                    :pin_hash,
                    :pin_retry
                  ])

                Repo.insert!(
                  struct(
                    Character,
                    Map.merge(fields, %{session_id: copy.id, sheet: Map.delete(c.sheet, "undo")})
                  )
                )
              end

              {:ok, copy, {:session_created, nil}}

            _ ->
              {:error, "Choose an unused session alias."}
          end

        _ ->
          :error
      end
    end)
  end

  def manage(_, _, _, _), do: {:error, "GM only."}
end
