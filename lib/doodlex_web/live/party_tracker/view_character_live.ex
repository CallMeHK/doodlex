defmodule DoodlexWeb.PartyTracker.ViewCharacterLive do
  use Phoenix.LiveView
  alias Doodlex.PartyTracker.{Table, Revision}
  alias DoodlexWeb.PartyTracker.Play
  import DoodlexWeb.PartyTracker.Combat
  alias Phoenix.LiveView.JS
  defdelegate mount(params, session, socket), to: Play
  defdelegate handle_event(event, params, socket), to: Play
  defdelegate handle_info(message, socket), to: Play

  def render(assigns) do
    revision = Revision.of(Revision.notes(assigns.character))

    assigns =
      assign(assigns,
        c: assigns.character,
        revision: revision,
        conflict: assigns.bio_draft && assigns.bio_draft["revision"] != revision,
        editable: Table.editable?(assigns.session, assigns.character, assigns.actor)
      )

    ~H"""
    <main class="container party my-8">
      <a href={@path}>Back to session</a>
      <div class="char-header between">
        <h2>{@c.character_name}</h2>
        <details class="dropdown">
          <summary role="button" class="outline">Actions</summary>
          <ul>
            <li :if={@editable}><a href={"#{@path}/character/edit/#{@c.id}"}>Edit Character</a></li>
            <li :if={@editable}><a href="#" phx-click="duplicate">Duplicate Character</a></li>
            <li><a href="#" phx-click="export">Export JSON</a></li>
            <li :if={@editable}>
              <a
                href="#"
                phx-click={JS.set_attribute({"open", "true"}, to: "#delete-character-modal")}
              >Delete Character</a>
            </li>
          </ul>
        </details>
      </div>
      <p :if={@notice} role="alert">{@notice}</p>
      <mark :if={@session.board["turn"] == @c.id}>Your turn · Round {@session.board["round"]}</mark>
      <.conditions />
      <section class="party-cards">
        <article>
          <img
            class="portrait"
            src={@c.character_picture}
            alt={@c.character_name}
            referrerpolicy="no-referrer"
          />
          <.stats c={@c} />
          <.claim c={@c} session={@session} actor={@actor} />
          <.controls :if={@editable} c={@c} detail={true} />
        </article>
        <article>
          <h4>Spell slots &amp; resources</h4>
          <div :for={{name, [n, m]} <- @c.sheet["counters"] || %{}} class="inline-party">
            <strong>{name} · {n} / {m}</strong>
            <button
              :for={{by, label} <- [{"-1", "−"}, {"1", "+"}, {"remove", "Remove"}]}
              :if={@editable}
              class="outline"
              phx-click="adjust"
              phx-value-by={by}
              phx-value-name={name}
            >{label}</button>
          </div>
          <form :if={@editable} phx-submit="counter">
            <select name="type" aria-label="Counter type"><option value="resource">Resource</option><option value="spell">
              Spell slots
            </option></select>
            <input
              name="name"
              aria-label="Resource name or spell level"
              placeholder="Resource name or spell level"
              maxlength="40"
              required
            />
            <input
              type="number"
              name="limit"
              min="1"
              max="999"
              aria-label="Maximum"
              placeholder="Maximum"
              required
            />
            <button>Add counter</button>
          </form>
          <div id={"notes-#{if @bio_draft, do: @bio_draft["revision"], else: @revision}"}>
            <form id="character-notes" method="post" phx-submit="bio" phx-change="draft-bio">
              <input
                type="hidden"
                name="revision"
                value={if @bio_draft, do: @bio_draft["revision"], else: @revision}
              />
              <div :if={@conflict} role="alert">
                Another player saved changes. Copy your draft before reloading.
                <p>Saved background · {@c.sheet["background"]}</p>
                <p>Saved notes · {@c.sheet["notes"]}</p>
                <button type="button" phx-click="discard-bio">Discard draft and reload</button>
              </div>
              <label>Background<textarea name="background" maxlength="4000" readonly={!@editable}>{(@bio_draft || @c.sheet)["background"]}</textarea></label>
              <label>Character notes<textarea name="notes" maxlength="4000" readonly={!@editable}>{(@bio_draft || @c.sheet)["notes"]}</textarea></label>
              <button :if={@editable} disabled={@conflict}>Save notes</button>
            </form>
          </div>
        </article>
      </section>
      <dialog :if={@editable} id="delete-character-modal">
        <article>
          <h3>Move {@c.character_name} to the recycle bin?</h3>
          <button phx-click="delete">Delete Character</button>
          <button
            class="outline"
            phx-click={JS.remove_attribute("open", to: "#delete-character-modal")}
          >Cancel</button>
        </article>
      </dialog>
    </main>
    """
  end
end
