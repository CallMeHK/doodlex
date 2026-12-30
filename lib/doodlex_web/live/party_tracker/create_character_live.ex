defmodule DoodlexWeb.PartyTracker.CreateCharacterLive do

  # In Phoenix v1.6+ apps, the line is typically: use MyAppWeb, :live_view
  use Phoenix.LiveView
  import DoodlexWeb.CoreComponents
  alias Doodlex.PartyTracker.Character
  alias Doodlex.PartyTracker.Session

  def render(assigns) do
    ~H"""
      <main class="container my-8">
         <section>
            <h2><%= if @method == :edit, do: "Edit Character", else: "Create a Character" %></h2>
         </section>
         <section id="intro">
            <div class="md-section">
              <.form  
                for={@form} 
                id="character_form" 
                phx-change="change_character_form" 
                phx-submit={if @method == :edit, do: "edit_character_form", else: "submit_character_form"}
              >
                <fieldset class='grid'>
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

                <fieldset class='grid'>
                  <label>
                    Heritage
                    <.finput
                      placeholder="Human, Elf, Orc..."
                      field={@form[:character_heritage]}
                    />
                  </label>
                  <label>
                    Picture URL
                    <.finput
                      placeholder="Use a URL from mostly anywhere"
                      field={@form[:character_picture]}
                    />
                  </label>
                </fieldset>

                <fieldset class='grid'>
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
                  <p style="color: red"><%= elem(@errors, 1) %></p>
                <% end %>
                <input
                  id="character_form_submit"
                  type="submit"
                  value={if @method == :edit, do: "Save Changes", else: "Create Character"}
                />
              </.form>
            </div>
         </section>
      </main>
    """
  end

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
        :character_name, :character_class, :character_heritage, :character_picture, :character_level, :character_max_hp, :character_ac, :character_cdc
      ])
      |> validate_required([
        :character_name, :character_class, :character_heritage, :character_picture, :character_level, :character_max_hp, :character_ac, :character_cdc
      ])
      |> validate_number(:character_max_hp, greater_than: 0)
    end
  end

  defp assign_form(socket, %Ecto.Changeset{} = changeset) do
    assign(socket, :form, to_form(changeset))
  end

  def mount(%{"method" => "edit"} = params, _session, socket) do
    maybe_id = Map.get(params, "session_id")
    maybe_character_id = Map.get(params, "id")

    case {Session.get(maybe_id), Character.get(maybe_character_id)} do
      {%Session{id: id}, %Character{id: character_id, session_id: ^maybe_id} = character} ->
        form_values = Map.take(character, [
        :character_name, :character_class, :character_heritage, :character_picture, :character_level, :character_max_hp, :character_ac, :character_cdc
      ])
        {:ok, 
          socket
          |> assign(:errors, {:no_submit, ""})
          |> assign(:session_id, id)
          |> assign(:method, :edit)
          |> assign(:character_id, character_id)
          |> assign_form(CharacterForm.changeset(%CharacterForm{} |> Map.merge(form_values)))
        }
      _ -> 
        {:ok, redirect(socket, to: "/party-tracker")}
    end
  end

  def mount(params, _session, socket) do
    maybe_id = Map.get(params, "session_id")

    case Session.get(maybe_id) do
      %Session{id: id} ->
        {:ok, 
          socket
          |> assign(:errors, {:no_submit, ""})
          |> assign(:session_id, id)
          |> assign(:method, :create)
          |> assign_form(CharacterForm.changeset(%CharacterForm{}))
        }
      _ -> 
        {:ok, redirect(socket, to: "/party-tracker")}
    end
  end

  def handle_event("change_character_form", %{"character_form" => params}, socket) do
    form = CharacterForm.changeset(%CharacterForm{}, params) |> to_form(action: :validate)
    {:noreply, assign(socket, form: form)}
  end

  def handle_event(event, %{"character_form" => params}, socket)
      when event in ["submit_character_form", "edit_character_form"] do
    # Revalidate on submit. Only fields declared by CharacterForm are editable.
    changeset = CharacterForm.changeset(%CharacterForm{}, params)

    if changeset.valid? do
      case save_character(socket.assigns, changeset.changes) do
        {:ok, character} ->
          path = "/party-tracker/session/#{character.session_id}/character/#{character.id}"
          {:noreply, redirect(socket, to: path)}

        {:error, _} ->
          {:noreply, assign(socket, :errors, {:error, "Unable to save character. Please try again."})}
      end
    else
      {:noreply,
       assign(socket,
         form: to_form(changeset, action: :validate),
         errors: {:error, "Must fill out all fields. Max HP must be positive."}
       )}
    end
  end

  defp save_character(%{method: :create, session_id: session_id}, attrs) do
    Character.create(Map.put(attrs, :session_id, session_id))
  end

  defp save_character(%{method: :edit, character_id: id}, attrs) do
    Character.update(id, attrs)
  end
end

# Character portrait dropdown that works if i want it later
#                <fieldset class='grid'>
#                  <details class="dropdown" id="portrait_dropdown">
#                    <summary><%= Map.get(@form[:character_portrait], :value) || "Select a Portrait" %></summary>
#                    <ul onclick="document.getElementById('portrait_dropdown').open = false">
#                      <li phx-click="dropdown" phx-value-class="Bard"><a href="#">Bard</a></li>
#                      <li phx-click="dropdown" phx-value-class="Barbarian"><a href="#">Barbarian</a></li>
#                      <li phx-click="dropdown" phx-value-class="Inventor"><a href="#">Inventor</a></li>
#                    </ul>
#                  </details>
#                </fieldset>
                


#  def handle_event("dropdown", %{"class" => class}, socket) do
#    form_data = socket.assigns.form.params
#
#    new_form = Map.merge(form_data, %{"character_portrait"})
#
#    form = %CharacterForm{}
#    |> CharacterForm.changeset(character_form)
#    |> to_form(action: :validate)
#
#    {:noreply, 
#      socket
#      |> assign(form: form)
#    }
#
#    {:noreply, socket}
#  end
