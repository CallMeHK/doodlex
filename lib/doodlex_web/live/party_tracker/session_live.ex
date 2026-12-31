defmodule DoodlexWeb.PartyTracker.SessionLive do
  use Phoenix.LiveView
  alias Doodlex.PartyTracker.Table
  alias DoodlexWeb.PartyTracker.Play
  import DoodlexWeb.PartyTracker.Combat

  def mount(params, session, socket),
    do: Play.mount(Map.take(params, ["session_id"]), session, socket)

  defdelegate handle_event(event, params, socket), to: Play
  defdelegate handle_info(message, socket), to: Play

  def render(assigns) do
    revision = to_string(Map.get(assigns.session.board, "journal_revision", 0))

    assigns =
      assign(assigns,
        revision: revision,
        conflict: assigns.draft && assigns.draft["revision"] != revision
      )

    ~H"""
    <main class="container party my-8">
      <div class="session-header between">
        <h2>{@session.name}</h2>
        <details class="dropdown">
          <summary role="button" class="outline">Session</summary>
          <ul>
            <li :if={Table.create?(@session, @actor)}>
              <a href={@path<>"/character/create"}>Create Character</a>
            </li>
            <li :if={@actor.gm && !@session.archived}><a href={@path<>"/edit"}>Edit Session</a></li>
            <li><a href="/party-tracker">Switch campaign</a></li>
          </ul>
        </details>
      </div>
      <p>{@session.description}</p>
      <p :if={@notice} role="alert">{@notice}</p>
      <div class="between">
        <strong>{if @session.archived,
          do: "Archived · read only",
          else:
            %{
              "open" => "Open",
              "protected" => "Protected",
              "gm" => "GM controlled",
              "spectator" => "Spectator"
            }[@session.mode]}</strong>
        <small>{length(@online)} online · {Enum.join(@online, ", ")}</small>
      </div>
      <p :if={@session.mode == "protected" && !@session.archived}>
        <small>Claim an available character with a PIN to control it. Everyone with the link can still read sheets and notes.</small>
      </p>
      <div class="party-tools">
        <details id="invite-panel" phx-mounted={Phoenix.LiveView.JS.ignore_attributes("open")}>
          <summary>Invite &amp; presence</summary>
          <div
            id="invite"
            phx-hook="Invite"
            data-path={@path}
            data-id={@session.id}
            data-name={@session.name}
            data-archived={to_string(@session.archived)}
          >
            <img width="180" alt="Invitation QR code" />
            <p>Alias <b>{@session.alias}</b></p>
            <button type="button" data-copy="url">Copy invitation link</button>
            <button type="button" data-copy="alias">Copy alias</button>
            <button type="button" data-copy="qr">Copy QR code</button>
            <output></output>
          </div>
          <form class="inline-party" phx-submit="nickname">
            <input
              name="name"
              aria-label="Display name"
              maxlength="40"
              placeholder="Display name"
              required
            /><button>Set name</button>
          </form>
        </details>
        <details id="journal-panel" phx-mounted={Phoenix.LiveView.JS.ignore_attributes("open")}>
          <summary>Party journal</summary>
          <div :if={@conflict} role="alert">
            Another player saved a new journal. Copy any draft text you want to keep before reloading.
            <p :for={k <- ~w(objectives reminders notes)}><b>Saved {k}</b> {@session.board[k]}</p>
            <button type="button" phx-click="discard-draft">Discard draft and reload</button>
          </div>
          <form id="party-journal" method="post" phx-submit="journal" phx-change="draft">
            <input
              type="hidden"
              name="revision"
              value={if @draft, do: @draft["revision"], else: @revision}
            />
            <label :for={k <- ~w(objectives reminders notes)}>
              {String.capitalize(k)}
              <textarea name={k} maxlength="4000" readonly={!Table.contribute?(@session, @actor)}>{(@draft || @session.board)[k]}</textarea>
            </label>
            <button :if={Table.contribute?(@session, @actor)} disabled={@conflict}>Save journal</button>
          </form>
        </details>
        <details id="inventory-panel" phx-mounted={Phoenix.LiveView.JS.ignore_attributes("open")}>
          <summary>Party inventory</summary>
          <p :for={{item, n} <- @session.board["inventory"] || %{}}>{item} × {n}</p>
          <form :if={Table.contribute?(@session, @actor)} phx-submit="inventory">
            <label>Gold, equipment or loot<input
              name="item"
              placeholder="Gold"
              maxlength="80"
              required
            /></label>
            <label>New quantity (0 removes)<input
              type="number"
              min="0"
              max="99999999"
              name="quantity"
              required
            /></label>
            <button>Set quantity</button>
          </form>
        </details>
        <details id="activity-panel" phx-mounted={Phoenix.LiveView.JS.ignore_attributes("open")}>
          <summary>Activity history</summary>
          <p :for={entry <- @session.board["history"] || []}>
            <small>{entry["time"]} {if entry["round"], do: "· Round #{entry["round"]}"}</small><br />{entry[
              "text"
            ]}
          </p>
        </details>
        <details
          :if={Table.create?(@session, @actor)}
          id="import-panel"
          phx-mounted={Phoenix.LiveView.JS.ignore_attributes("open")}
        >
          <summary>Import character</summary>
          <form method="post" id="import-character" phx-hook="ImportCharacter">
            <input type="file" accept=".json,application/json" aria-label="Character JSON" required />
            <input
              :if={@session.mode == "protected"}
              type="password"
              name="pin"
              placeholder="New PIN"
              pattern="[0-9]{4,8}"
              required={!@actor.gm}
            />
            <button>Import JSON</button>
            <output></output>
          </form>
        </details>
        <details
          :if={@bin != [] && Table.create?(@session, @actor)}
          id="bin-panel"
          phx-mounted={Phoenix.LiveView.JS.ignore_attributes("open")}
        >
          <summary>Recycle bin ({length(@bin)})</summary>
          <div :for={c <- @bin}>
            <b>{c.character_name}</b>
            <.claim c={c} actor={@actor} session={@session} />
            <button :if={Table.editable?(@session, c, @actor)} phx-click="restore" phx-value-id={c.id}>Restore</button>
          </div>
        </details>
        <details
          :if={@actor.gm}
          id="gm-panel"
          phx-mounted={Phoenix.LiveView.JS.ignore_attributes("open")}
        >
          <summary>GM settings</summary>
          <form :if={!@session.archived} phx-submit="mode">
            <p>
              <small>Open lets guests run combat. Protected limits edits to claimed sheets. GM controlled lets guests edit only the journal and inventory. Spectator gives guests read-only access.</small>
            </p>
            <select name="mode" aria-label="Access">
              <option
                :for={
                  {mode, label} <- [
                    {"open", "Open"},
                    {"protected", "Protected by PIN"},
                    {"gm", "GM controlled"},
                    {"spectator", "Spectator"}
                  ]
                }
                value={mode}
                selected={mode == @session.mode}
              >
                {label}
              </option>
            </select>
            <button>Save access</button>
          </form>
          <p>
            <small>Duplicates start with the active roster, no PINs and an empty journal, inventory and history.</small>
          </p>
          <form phx-submit="copy">
            <input name="alias" placeholder="New alias" aria-label="New alias" required />
            <button>Duplicate session</button>
          </form>
          <button phx-click={if @session.archived, do: "unarchive", else: "archive"} class="outline">{if @session.archived,
            do: "Restore session",
            else: "Archive session"}</button>
        </details>
      </div>
      <div class="inline-party">
        <strong :if={@session.board["round"]}>Round {@session.board["round"]}</strong>
        <button :if={Table.shared?(@session, @actor) && @characters != []} phx-click="next">{if @session.board[
                                                                                                  "turn"
                                                                                                ],
                                                                                                do:
                                                                                                  "Next turn",
                                                                                                else:
                                                                                                  "Start encounter"}</button>
        <button
          :if={Table.shared?(@session, @actor) && @session.board["round"]}
          class="outline"
          phx-click="end"
        >End encounter</button>
      </div>
      <p :if={@characters == []}>
        No characters yet.
        <span :if={Table.create?(@session, @actor)}>Use Session to create one or import a JSON file.</span>
      </p>
      <.conditions />
      <section class="party-cards">
        <.card
          :for={c <- @characters}
          c={c}
          editable={Table.editable?(@session, c, @actor)}
          expanded={MapSet.member?(@expanded, to_string(c.id))}
          session={@session}
          actor={@actor}
          path={@path}
        />
      </section>
    </main>
    """
  end

  defp card(assigns) do
    ~H"""
    <article
      id={"card-#{@c.id}"}
      class={["character-card", @session.board["turn"] == @c.id && "active-turn"]}
    >
      <mark :if={@session.board["turn"] == @c.id}>Current turn</mark>
      <div class="between">
        <b>{@c.character_name}</b>
        <details class="dropdown">
          <summary role="button" class="outline">Actions</summary>
          <ul>
            <li><a href={"#{@path}/character/#{@c.id}"}>Go to Character</a></li>
            <li :if={@editable}><a href={"#{@path}/character/edit/#{@c.id}"}>Edit Character</a></li>
            <li :if={@editable}>
              <a href="#" phx-click="toggle" phx-value-id={@c.id}>Toggle HP Buttons</a>
            </li>
          </ul>
        </details>
      </div>
      <a href={"#{@path}/character/#{@c.id}"}><img
        class="portrait"
        src={@c.character_picture}
        alt={@c.character_name}
        referrerpolicy="no-referrer"
      /></a>
      <.stats c={@c} />
      <.claim session={@session} actor={@actor} c={@c} />
      <button :if={@editable} class="outline" phx-click="toggle" phx-value-id={@c.id}>{if @expanded,
        do: "Hide controls",
        else: "HP & combat"}</button>
      <.controls :if={@editable && @expanded} c={@c} detail={false} />
    </article>
    """
  end
end
