defmodule DoodlexWeb.PartyTracker.CreateSessionLive do
  # In Phoenix v1.6+ apps, the line is typically: use MyAppWeb, :live_view
  use Phoenix.LiveView
  import DoodlexWeb.CoreComponents
  alias Doodlex.PartyTracker.{Events, Revision}
  alias DoodlexWeb.PartyTracker.Editor
  alias Doodlex.PartyTracker.Session

  def render(assigns) do
    ~H"""
    <main class="container my-8">
      <section>
        <h2>{if @method == :edit, do: "Edit session", else: "Create a Session"}</h2>
      </section>
      <section id="intro">
        <div class="md-section" id={if @method == :edit, do: "editor-#{@revision}"}>
          <.form
            for={@form}
            id="session_form"
            method="post"
            phx-change="change_session_form"
            phx-submit={if @method == :edit, do: "edit_session_form", else: "submit_session_form"}
          >
            <Editor.guard_fields :if={@method == :edit} revision={@revision} conflict={@conflict} />
            <fieldset>
              <label>
                Session name
                <.finput
                  placeholder="Outlaws of Alkenstar, Waterdeep, etc"
                  field={@form[:name]}
                />
              </label>
              <label>
                Session Description
                <.finput
                  placeholder="A Tale Among Tales!"
                  field={@form[:description]}
                />
              </label>
              <label>
                Session Alias
                <.finput
                  placeholder="A Tale Among Tales!"
                  field={@form[:alias]}
                />
              </label>
            </fieldset>

            <%= if elem(@errors, 0) == :error do %>
              <p style="color: red">{elem(@errors, 1)}</p>
            <% end %>
            <input
              id="session_form_submit"
              type="submit"
              disabled={@method == :edit && @conflict}
              value={if @method == :edit, do: "Save Changes", else: "Create Session"}
            />
          </.form>
        </div>
      </section>
    </main>
    """
  end

  defmodule SessionForm do
    use Ecto.Schema
    import Ecto.Changeset

    embedded_schema do
      field :name, :string
      field :description, :string
      field :alias, :string
    end

    def changeset(form, params \\ %{}) do
      form
      |> cast(params, [:name, :description, :alias])
      |> validate_required([:name, :description, :alias])
    end
  end

  defp assign_form(socket, %Ecto.Changeset{} = changeset) do
    assign(socket, :form, to_form(changeset))
  end

  def mount(_, _, %{assigns: %{current_user: user}} = socket)
      when not is_map(user) or user.super_user != true, do: {:ok, redirect(socket, to: "/")}

  def mount(%{"method" => "edit", "session_id" => session_id}, _session, socket) do
    if connected?(socket), do: Events.subscribe(session_id)

    case Session.get(session_id) do
      %Session{archived: false} = s ->
        fields = Revision.metadata(s)

        {:ok,
         socket
         |> assign(method: :edit, session_id: s.id, errors: {:no_submit, ""})
         |> Editor.load(fields, metadata_form(fields))}

      _ ->
        {:ok, redirect(socket, to: "/party-tracker")}
    end
  end

  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:errors, {:no_submit, ""})
     |> assign(:method, :create)
     |> assign_form(SessionForm.changeset(%SessionForm{}))}
  end

  defp metadata_form(fields), do: SessionForm.changeset(struct(SessionForm, fields)) |> to_form()

  def handle_info({:party, :session_updated, _, _}, socket), do: {:noreply, sync(socket)}
  def handle_info({:party, _, _, _}, socket), do: {:noreply, socket}

  defp sync(socket) do
    case Session.get(socket.assigns.session_id) do
      %Session{archived: false} = s -> Editor.sync(socket, Revision.metadata(s), &metadata_form/1)
      _ -> redirect(socket, to: "/party-tracker/session/all")
    end
  end

  def handle_event("reload-editor", _, socket),
    do: {:noreply, sync(assign(socket, dirty: false, revision: nil))}

  def handle_event("change_session_form", %{"session_form" => params} = values, socket) do
    socket = Editor.draft(socket, values)
    changeset = SessionForm.changeset(%SessionForm{}, params)

    {:noreply,
     assign(socket, form: to_form(changeset, action: :validate), errors: {:no_submit, ""})}
  end

  def handle_event(event, %{"session_form" => params} = values, socket)
      when event in ["submit_session_form", "edit_session_form"] do
    changeset = SessionForm.changeset(%SessionForm{}, params)
    socket = socket |> Editor.draft(values) |> assign_form(changeset)

    with {:ok, fields} <- Ecto.Changeset.apply_action(changeset, :validate),
         {:ok, session} <- save(socket.assigns, Map.take(fields, [:name, :description, :alias])) do
      {:noreply, redirect(socket, to: "/party-tracker/session/#{session.id}")}
    else
      {:error, %Ecto.Changeset{data: %SessionForm{}}} ->
        {:noreply, assign(socket, errors: {:error, "Must fill out all fields."})}

      {:error, %Ecto.Changeset{errors: [alias: _]}} ->
        {:noreply,
         assign(socket, errors: {:error, "That alias is already in use. Choose another."})}

      {:error, _} ->
        {:noreply, assign(socket, errors: {:error, "Unable to save session."})}
    end
  end

  defp save(%{method: :create}, attrs), do: Session.create(attrs)

  defp save(%{method: :edit, session_id: id, revision: rev}, attrs),
    do: Session.update(id, attrs, rev)
end
