defmodule DoodlexWeb.PartyTracker.Combat do
  use Phoenix.Component
  alias Doodlex.PartyTracker.Table

  def claim(assigns) do
    ~H"""
    <form
      :if={
        !@session.archived && @session.mode == "protected" && (!@c.deleted || @c.pin_hash) &&
          !Table.editable?(@session, @c, @actor)
      }
      method="post"
      phx-submit="unlock"
      class="inline-party"
    >
      <input type="hidden" name="_id" value={@c.id} />
      <input
        type="password"
        aria-label="Character PIN"
        placeholder="4–8 digit PIN"
        inputmode="numeric"
        name="pin"
        pattern="[0-9]{4,8}"
        required
        autocomplete="off"
      />
      <button>{if @c.pin_hash, do: "Unlock", else: "Claim"}</button>
    </form>
    <button
      :if={@actor.gm && @c.pin_hash && !@session.archived}
      phx-click="release"
      phx-value-id={@c.id}
      class="outline"
    >Clear PIN</button>
    """
  end

  def stats(assigns) do
    ~H"""
    <div>
      <small>Level {@c.character_level} {@c.character_heritage} {@c.character_class} · AC {@c.character_ac} · Class DC {@c.character_cdc}</small>
      <.live_component
        module={Doodlex.PartyTracker.Components.Healthbar}
        id={"hp-#{@c.id}"}
        current_hp={@c.character_current_hp}
        max_hp={@c.character_max_hp}
      />
      <strong :if={(@c.sheet["temp"] || 0) > 0}>+{@c.sheet["temp"]} temporary HP</strong>
      <div class="inline-party">
        <small>Initiative {@c.sheet["initiative"] || 0}</small>
        <mark :for={name <- @c.sheet["conditions"] || []}>{name}</mark>
      </div>
      <p :if={@c.character_current_hp == 0}>
        Death saves · {@c.sheet["successes"] || 0} successes · {@c.sheet["failures"] || 0} failures
        <b :if={@c.sheet["successes"] == 3}>Stable</b><b :if={@c.sheet["failures"] == 3}>Dead</b>
      </p>
    </div>
    """
  end

  def controls(assigns) do
    ~H"""
    <div class="combat">
      <div class="quick">
        <button
          :for={n <- [-1, -5, -10, 1, 5, 10]}
          class={if n < 0, do: "hurt", else: "heal"}
          phx-click="update-hp"
          phx-value-update={n}
          phx-value-id={@c.id}
        >
          {if @detail,
            do: if(n < 0, do: "#{abs(n)} Damage", else: "Heal #{n}"),
            else: if(n > 0, do: "+#{n}", else: n)}
        </button>
      </div>
      <%!-- These forms contain only local drafts and an immutable character ID. --%>
      <form id={"hp-draft-#{@c.id}"} class="inline-party" phx-submit="hp" phx-update="ignore">
        <input type="hidden" name="_id" value={@c.id} />
        <input
          type="number"
          aria-label="HP amount"
          name="amount"
          min="1"
          max="99999"
          placeholder="Amount"
          required
        />
        <select name="kind" aria-label="HP action"><option value="damage">Damage</option><option value="heal">
          Heal
        </option><option value="temporary">Temp HP</option></select>
        <button>Apply</button>
      </form>
      <button :if={@c.sheet["undo"]} class="outline" phx-click="undo" phx-value-id={@c.id}>Undo last HP change</button>
      <div :if={@c.character_current_hp == 0} class="inline-party">
        <button
          :for={
            {k, label} <- [
              {"successes", "Success"},
              {"failures", "Failure"},
              {"reset", "Reset saves"}
            ]
          }
          phx-click="save"
          phx-value-id={@c.id}
          phx-value-mark={k}
        >{label}</button>
      </div>
      <form class="inline-party" phx-submit="initiative">
        <input type="hidden" name="_id" value={@c.id} />
        <input
          type="number"
          name="score"
          aria-label="Initiative"
          value={@c.sheet["initiative"]}
          placeholder="Initiative"
          min="-99"
          max="999"
          required
        />
        <button>Set initiative</button>
      </form>
      <form
        id={"condition-draft-#{@c.id}"}
        class="inline-party"
        phx-submit="condition"
        phx-update="ignore"
      >
        <input type="hidden" name="_id" value={@c.id} />
        <input
          name="name"
          aria-label="Condition"
          placeholder="Condition"
          list="conditions"
          maxlength="40"
          required
        />
        <button>Toggle condition</button>
      </form>
      <button
        :for={name <- @c.sheet["conditions"] || []}
        class="outline"
        phx-click="condition"
        phx-value-id={@c.id}
        phx-value-name={name}
      >Remove {name}</button>
    </div>
    """
  end

  def conditions(assigns) do
    ~H"""
    <datalist id="conditions">
      <option
        :for={
          name <-
            ~w(Blinded Charmed Deafened Exhausted Frightened Grappled Incapacitated Invisible Paralyzed Petrified Poisoned Prone Restrained Stunned Unconscious)
        }
        value={name}
      />
    </datalist>
    """
  end
end
