defmodule DoodlexWeb.PartyTracker.CreateCharacterLive do
  # In Phoenix v1.6+ apps, the line is typically: use MyAppWeb, :live_view
  use Phoenix.LiveView
  import DoodlexWeb.CoreComponents
  alias Doodlex.PartyTracker.{Events, Revision}
  alias DoodlexWeb.PartyTracker.Editor
  alias Doodlex.PartyTracker.Character
  alias Doodlex.PartyTracker.{Session, Table, Sheet}
  alias DoodlexWeb.PartyTracker.Play

  def render(assigns) do
    ~H"""
    <main class="container my-8">
      <section>
        <h2>{if @method == :edit, do: "Edit Character", else: "Create a Character"}</h2>
      </section>
      <section id="intro">
        <div class="md-section" id={if @method == :edit, do: "editor-#{@revision}"}>
          <.form
            for={@form}
            id="character_form"
            method="post"
            phx-change="change_character_form"
            phx-submit={if @method == :edit, do: "edit_character_form", else: "submit_character_form"}
          >
            <Editor.guard_fields :if={@method == :edit} revision={@revision} conflict={@conflict} />
            <fieldset class="grid">
              <label>
                Name
                <.finput
                  placeholder="Grognak, Duga, Larry..."
                  field={@form[:character_name]}
                />
              </label>
              <label>
                Class
                <.finput
                  placeholder="Bard, Barbarian..."
                  field={@form[:character_class]}
                />
              </label>
            </fieldset>

            <fieldset class="grid">
              <label>
                Heritage
                <.finput
                  placeholder="Human, Elf, Orc..."
                  field={@form[:character_heritage]}
                />
              </label>
            </fieldset>

            <fieldset id="portrait-picker" phx-hook="Portrait">
              <legend>Character portrait</legend>
              <input
                type="hidden"
                name={@form[:character_picture].name}
                value={@form[:character_picture].value}
              />
              <div class="portrait-upload">
                <div class="portrait-preview">
                  <img
                    :if={Sheet.portrait?(@form[:character_picture].value)}
                    src={@form[:character_picture].value}
                    alt="Selected portrait"
                    referrerpolicy="no-referrer"
                  />
                  <small :if={!Sheet.portrait?(@form[:character_picture].value)}>Preview</small>
                </div>
                <div>
                  <label>
                    Upload portrait
                    <input
                      type="file"
                      accept="image/png,image/jpeg,image/webp"
                      aria-describedby="portrait-help"
                    />
                  </label>
                  <small id="portrait-help">Choose or drop a PNG, JPEG or WebP up to 10 MB. No URL needed.</small>
                  <output id="portrait-status" phx-update="ignore" aria-live="polite"></output>
                </div>
              </div>
              <small>Or choose a built-in portrait</small>
              <div class="portraits">
                <button
                  :for={name <- ~w(wizard knight ranger druid)}
                  type="button"
                  class="outline"
                  data-portrait={name}
                >
                  <img src={"/images/#{name}.svg"} alt={String.capitalize(name)} width="64" />
                </button>
              </div>
              <label>
                Picture URL
                <input
                  type="text"
                  name="portrait_url"
                  placeholder="Optional image link"
                  value={picture_url(@form[:character_picture].value)}
                />
              </label>
            </fieldset>
            <label :if={@method == :create && @session.mode == "protected"}>
              Character PIN (4–8 digits)
              <input
                type="password"
                name="pin"
                inputmode="numeric"
                pattern="[0-9]{4,8}"
                autocomplete="new-password"
                required={!@actor.gm}
              />
            </label>
            <fieldset class="grid">
              <label>
                Level
                <.finput
                  type="number"
                  field={@form[:character_level]}
                />
              </label>
              <label>
                Max HP
                <.finput
                  type="number"
                  min="1"
                  field={@form[:character_max_hp]}
                />
              </label>
              <label>
                Armor Class (AC)
                <.finput
                  type="number"
                  field={@form[:character_ac]}
                />
              </label>
              <label>
                Class Save DC (CDC)
                <.finput
                  type="number"
                  field={@form[:character_cdc]}
                />
              </label>
            </fieldset>

            <%= if elem(@errors, 0) == :error do %>
              <p style="color: red">{elem(@errors, 1)}</p>
            <% end %>
            <input
              id="character_form_submit"
              type="submit"
              disabled={@method == :edit && @conflict}
              value={if @method == :edit, do: "Save Changes", else: "Create Character"}
            />
          </.form>
        </div>
      </section>
    </main>
    """
  end

  defp picture_url("data:" <> _), do: ""
  defp picture_url(value), do: value

  defmodule CharacterForm do
    use Ecto.Schema
    import Ecto.Changeset

    embedded_schema do
      field :character_name, :string
      field :character_class, :string
      field :character_heritage, :string
      field :character_picture, :string
      field :character_level, :integer
      field :character_max_hp, :integer
      field :character_ac, :integer
      field :character_cdc, :integer
    end

    def changeset(form, params \\ %{}) do
      form
      |> cast(params, [
        :character_name,
        :character_class,
        :character_heritage,
        :character_picture,
        :character_level,
        :character_max_hp,
        :character_ac,
        :character_cdc
      ])
      |> validate_required([
        :character_name,
        :character_class,
        :character_heritage,
        :character_picture,
        :character_level,
        :character_max_hp,
        :character_ac,
        :character_cdc
      ])
      |> validate_number(:character_max_hp, greater_than: 0)
    end
  end

  defp assign_form(socket, %Ecto.Changeset{} = changeset) do
    assign(socket, :form, to_form(changeset))
  end

  def mount(%{"method" => "edit"} = params, _session, socket) do
    maybe_id = String.downcase(params["session_id"])
    maybe_character_id = Map.get(params, "id")

    if connected?(socket), do: Events.subscribe(maybe_id)
    actor = Play.actor(socket, maybe_id)

    case {Session.get(maybe_id), Character.get(maybe_character_id)} do
      {%Session{id: id} = s, %Character{id: character_id, session_id: ^maybe_id} = character} ->
        if Table.editable?(s, character, actor) or
             (not connected?(socket) and s.mode == "protected" and not s.archived) do
          fields = Revision.profile(character)

          {:ok,
           socket
           |> assign(:errors, {:no_submit, ""})
           |> assign(:session_id, id)
           |> assign(method: :edit, actor: actor, session: s)
           |> assign(:character_id, character_id)
           |> Editor.load(fields, profile_form(fields))}
        else
          {:ok, redirect(socket, to: "/party-tracker/session/#{id}/character/#{character_id}")}
        end

      _ ->
        {:ok, redirect(socket, to: "/party-tracker")}
    end
  end

  def mount(params, _session, socket) do
    maybe_id = String.downcase(params["session_id"])

    if connected?(socket), do: Events.subscribe(maybe_id)

    case Session.get(maybe_id) do
      %Session{id: id} = s ->
        actor = Play.actor(socket, id)

        if Table.create?(s, actor) do
          {:ok,
           socket
           |> assign(:errors, {:no_submit, ""})
           |> assign(:session_id, id)
           |> assign(method: :create, actor: actor, session: s)
           |> assign_form(CharacterForm.changeset(%CharacterForm{}))}
        else
          {:ok, redirect(socket, to: "/party-tracker/session/#{id}")}
        end

      _ ->
        {:ok, redirect(socket, to: "/party-tracker")}
    end
  end

  defp profile_form(fields),
    do: CharacterForm.changeset(struct(CharacterForm, fields)) |> to_form()

  def handle_info({:party, kind, sid, cid}, %{assigns: %{session_id: sid} = a} = socket) do
    if kind == :session_updated or
         (a.method == :edit and a.character_id == cid and
            kind in [:claim_updated, :profile_updated, :character_deleted, :character_restored]) do
      {:noreply, sync(socket)}
    else
      {:noreply, socket}
    end
  end

  defp sync(socket) do
    a = socket.assigns
    s = Session.get(a.session_id)
    c = if a.method == :edit, do: Character.get(a.character_id)
    socket = assign(socket, session: s)

    cond do
      a.method == :create and Table.create?(s, a.actor) ->
        socket

      c && Table.editable?(s, c, a.actor) ->
        Editor.sync(socket, Revision.profile(c), &profile_form/1)

      true ->
        redirect(socket, to: "/party-tracker/session/#{s.id}")
    end
  end

  def handle_event("reload-editor", _, socket),
    do: {:noreply, sync(assign(socket, dirty: false, revision: nil))}

  def handle_event("change_character_form", %{"character_form" => params} = values, socket) do
    socket = Editor.draft(socket, values)
    form = CharacterForm.changeset(%CharacterForm{}, params) |> to_form(action: :validate)
    {:noreply, assign(socket, form: form)}
  end

  def handle_event(event, %{"character_form" => params} = values, socket)
      when event in ["submit_character_form", "edit_character_form"] do
    socket = Editor.draft(socket, values)
    # Revalidate on submit. Only fields declared by CharacterForm are editable.
    changeset = CharacterForm.changeset(%CharacterForm{}, params)

    if changeset.valid? do
      case save_character(socket.assigns, changeset.changes, values["pin"]) do
        {:ok, character} ->
          path = "/party-tracker/session/#{character.session_id}/character/#{character.id}"

          {:noreply,
           redirect(
             if(socket.assigns.method == :create,
               do: Play.grant(socket, character),
               else: socket
             ),
             to: path
           )}

        {:error, msg} ->
          {:noreply, assign(socket, :errors, {:error, msg})}
      end
    else
      {:noreply,
       assign(socket,
         form: to_form(changeset, action: :validate),
         errors: {:error, "Must fill out all fields. Max HP must be positive."}
       )}
    end
  end

  defp save_character(%{method: :create} = a, attrs, pin),
    do: Table.create(a.session_id, a.actor, attrs, pin)

  defp save_character(%{method: :edit} = a, attrs, _pin),
    do:
      Table.character(
        a.session_id,
        a.character_id,
        a.actor,
        "edit",
        Map.put(attrs, :revision, a.revision)
      )
end
