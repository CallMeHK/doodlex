defmodule DoodlexWeb.PartyTracker.SessionLive do
  # In Phoenix v1.6+ apps, the line is typically: use MyAppWeb, :live_view
  use Phoenix.LiveView
  alias Doodlex.PartyTracker.Session
  alias Doodlex.PartyTracker.Character
  alias Doodlex.PartyTracker.Components
  use DoodlexWeb, :verified_routes

  def render(assigns) do
    ~H"""
    <div>
      <style>
        <%= "#session-#{@session.id} {" %>
          .popover-btn  {
            border: 1px solid gray;
            cursor: pointer;
            appearance: none;
            background-color: inherit;
            margin: 0;
            padding: 4px; 
          }
          .session-header {
            display: flex;
            justify-content: space-between;
          }
          .character-img-tray {
            width: 400px; 
            height:300px;
            background-color: #f0ecec;
          }
          .character-img-tray {
            width: 400px; 
            height:300px;
            background-color: #f0ecec;
          }
          @media (max-width: 450px) {
            .character-img-tray {
              width:312px; 
            }
          }
          .character-img-tray img {
            height:100%; 
            width:100%;
            object-fit: contain;
          }
          .character-card {
            margin-left: 20px;
            margin-right: 20px;
          }
          .characters {
            display: flex;
            flex-wrap: wrap;
            margin: 8px;
            justify-content: center;
            max-width:2200px;
          }
          .character-card-header {
            display: flex;
            justify-content: space-between;
          }
          .hp-btn {
            position: absolute;
            width: 400px;
            padding: 4px;
            display: flex;
            justify-content: space-between;
          }
          @media (max-width: 450px) {
            .hp-btn {
              width:312px; 
            }
          }
        }
      </style>
      <div id={"session-#{@session.id}"}>
        <main class="container my-8">
          <section>
            <div class="session-header mb-4">
              <h3 class="mt-3">{@session.name}</h3>
              <details class="dropdown mb-0">
                <summary role="button" class="outline">
                  <img src={~p"/images/wrench.svg"} width="32px" height="32px" />
                </summary>
                <ul style="transform: translateX(-75px);">
                  <li>
                    <a href={"/party-tracker/session/#{@session.id}/character/create"}>Create Character</a>
                  </li>
                  <%= if @is_super do %>
                    <li><a href={"/party-tracker/session/#{@session.id}/edit"}>Edit Session</a></li>
                  <% end %>
                  <li>
                    <a href={"/party-tracker/session/#{@session.id}"}>Alias: {@session.alias}</a>
                  </li>
                </ul>
              </details>
            </div>
            <p>{@session.description}</p>
          </section>
        </main>
        <div class="characters">
          <%= for character <- @characters do %>
            <article class="character-card">
              <header class="character-card-header">
                <div class="flex justify-center items-center">
                  <b>{"#{character.character_name} - #{character.character_heritage} #{character.character_class} #{character.character_level}"}</b>
                </div>
                <details class="dropdown mb-0" id={"character-dropdown-#{character.id}"}>
                  <summary role="button" class="outline p-1">...</summary>
                  <ul
                    style="transform: translateX(-75px);"
                    onclick={"document.getElementById('character-dropdown-#{character.id}').open = false"}
                  >
                    <li>
                      <a href={"/party-tracker/session/#{@session.id}/character/#{character.id}"}>Go to Character</a>
                    </li>
                    <li>
                      <a href={"/party-tracker/session/#{@session.id}/character/edit/#{character.id}"}>Edit Character</a>
                    </li>
                    <li>
                      <a href="#" phx-click="toggle-hp-buttons" phx-value-id={character.id}>Toggle HP Buttons</a>
                    </li>
                  </ul>
                </details>
              </header>
              <div class="flex justify-between">
                <p>AC: {character.character_ac |> Integer.to_string()}</p>
                <p>CDC: {character.character_cdc |> Integer.to_string()}</p>
              </div>
              <div class="character-img-tray mb-2">
                <%= if Enum.member?(@show_hp_btns, character.id) do %>
                  <div class="hp-btn">
                    <div>
                      <button
                        style="background-color:#a60808"
                        phx-click="update-hp"
                        phx-value-update="-1"
                        phx-value-id={character.id}
                      >-1</button>
                      <button
                        style="background-color:#a60808"
                        phx-click="update-hp"
                        phx-value-update="-5"
                        phx-value-id={character.id}
                      >-5</button>
                      <button
                        style="background-color:#a60808"
                        phx-click="update-hp"
                        phx-value-update="-10"
                        phx-value-id={character.id}
                      >-10</button>
                    </div>
                    <div>
                      <button phx-click="update-hp" phx-value-update="1" phx-value-id={character.id}>+1</button>
                      <button phx-click="update-hp" phx-value-update="5" phx-value-id={character.id}>+5</button>
                      <button phx-click="update-hp" phx-value-update="10" phx-value-id={character.id}>+10</button>
                    </div>
                  </div>
                <% end %>
                <img class="character_picture" src={character.character_picture} />
              </div>
              <.live_component
                module={Components.Healthbar}
                id={"#{character.id}-hp"}
                current_hp={character.character_current_hp}
                max_hp={character.character_max_hp}
              />
            </article>
          <% end %>
        </div>
      </div>
      <script>
        localStorage.setItem("recentSession", JSON.stringify({
          id: "<%= @session.id %>",
          name: "<%= @session.name %>",
        }))
      </script>
    </div>
    """
  end

  def mount(%{"session_id" => id}, _session, socket) do
    case Session.get(id) do
      %Session{} = session ->
        if connected?(socket), do: Character.subscribe(session.id)
        user = socket.assigns.current_user

        {:ok,
         assign(socket,
           session: session,
           characters: Character.get_by_session(session.id),
           is_super: user && user.super_user,
           show_hp_btns: []
         )}

      nil ->
        {:ok, redirect(socket, to: "/party-tracker")}
    end
  end

  def handle_info({:character_changed, _id}, socket), do: {:noreply, refresh(socket)}

  defp refresh(socket) do
    characters = Character.get_by_session(socket.assigns.session.id)
    ids = Enum.map(characters, & &1.id)

    assign(socket,
      characters: characters,
      show_hp_btns: Enum.filter(socket.assigns.show_hp_btns, &(&1 in ids))
    )
  end

  def handle_event("toggle-hp-buttons", %{"id" => raw_id}, socket) do
    case Enum.find(socket.assigns.characters, &(to_string(&1.id) == raw_id)) do
      nil ->
        {:noreply, socket}

      %{id: id} ->
        shown = socket.assigns.show_hp_btns
        buttons = if id in shown, do: List.delete(shown, id), else: [id | shown]
        {:noreply, assign(socket, show_hp_btns: buttons)}
    end
  end

  def handle_event("update-hp", %{"update" => delta, "id" => raw_id}, socket)
      when is_binary(raw_id) and is_binary(delta) do
    with {id, ""} <- Integer.parse(raw_id),
         {change, ""} <- Integer.parse(delta),
         true <- Enum.any?(socket.assigns.characters, &(&1.id == id)) do
      Character.update_hp(id, change)
      {:noreply, refresh(socket)}
    else
      _ -> {:noreply, socket}
    end
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}
end
