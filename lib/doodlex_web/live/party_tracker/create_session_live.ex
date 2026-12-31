defmodule DoodlexWeb.PartyTracker.CreateSessionLive do
  # In Phoenix v1.6+ apps, the line is typically: use MyAppWeb, :live_view
  use Phoenix.LiveView
  import DoodlexWeb.CoreComponents
  alias Doodlex.PartyTracker.Session

  def render(assigns) do
    ~H"""
    <main class="container my-8">
      <section>
        <h2>{if @method == :edit, do: "Edit session", else: "Create a Session"}</h2>
      </section>
      <section id="intro">
        <div class="md-section">
          <.form
            for={@form}
            id="session_form"
            phx-change="change_session_form"
            phx-submit={if @method == :edit, do: "edit_session_form", else: "submit_session_form"}
          >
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
    maybe_session = Session.get(session_id)

    case maybe_session do
      %Session{archived: false, name: name, description: description, alias: alias} ->
        {:ok,
         socket
         |> assign(:errors, {:no_submit, ""})
         |> assign(:session_id, session_id)
         |> assign(:method, :edit)
         |> assign_form(
           SessionForm.changeset(%SessionForm{
             name: name,
             description: description,
             alias: alias
           })
         )}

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

  def handle_event("change_session_form", %{"session_form" => params}, socket) do
    changeset = SessionForm.changeset(%SessionForm{}, params)

    {:noreply,
     assign(socket, form: to_form(changeset, action: :validate), errors: {:no_submit, ""})}
  end

  def handle_event(event, %{"session_form" => params}, socket)
      when event in ["submit_session_form", "edit_session_form"] do
    changeset = SessionForm.changeset(%SessionForm{}, params)
    socket = assign_form(socket, changeset)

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
  defp save(%{method: :edit, session_id: id}, attrs), do: Session.update(id, attrs)
end
