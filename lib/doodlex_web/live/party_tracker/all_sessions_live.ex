defmodule DoodlexWeb.PartyTracker.AllSessionsLive do
  # In Phoenix v1.6+ apps, the line is typically: use MyAppWeb, :live_view
  use Phoenix.LiveView
  alias Doodlex.PartyTracker.{Session, Events}
  alias Doodlex.PartyTracker.Character

  def render(assigns) do
    ~H"""
    <main class="container my-8">
      <section>
        <h2>All Sessions</h2>
      </section>
      <section id="sessions">
        <table>
          <thead>
            <tr>
              <th scope="col">Name</th>
              <th scope="col">Description</th>
              <th scope="col">Link</th>
            </tr>
          </thead>
          <tbody>
            <%= for session <- @sessions do %>
              <tr>
                <th scope="row">{session.name}</th>
                <td>{session.description}</td>
                <td><a href={"/party-tracker/session/#{session.id}"}>{session.id}</a></td>
              </tr>
            <% end %>
          </tbody>
        </table>
      </section>
      <section>
        <details
          :if={@archived != []}
          id="archived-sessions"
          phx-mounted={Phoenix.LiveView.JS.ignore_attributes("open")}
        >
          <summary>Archived sessions</summary>
          <p :for={s <- @archived}><a href={"/party-tracker/session/#{s.id}"}>{s.name}</a></p>
        </details>
        <h2>All Characters</h2>
      </section>
      <section id="characters">
        <table>
          <thead>
            <tr>
              <th scope="col">ID</th>
              <th scope="col">Name</th>
              <th scope="col">Session</th>
              <th scope="col">Link</th>
            </tr>
          </thead>
          <tbody>
            <%= for character <- @characters do %>
              <tr>
                <th scope="row">{character.id}</th>
                <td>{character.character_name}</td>
                <td>{character.session_id}</td>
                <td>
                  <a href={"/party-tracker/session/#{character.session_id}/character/#{character.id}"}>{"/party-tracker/session/#{character.session_id}/character/#{character.id}"}</a>
                </td>
              </tr>
            <% end %>
          </tbody>
        </table>
      </section>
    </main>
    """
  end

  def mount(_, _, %{assigns: %{current_user: user}} = socket)
      when not is_map(user) or user.super_user != true, do: {:ok, redirect(socket, to: "/")}

  def mount(_params, _session, socket) do
    if connected?(socket), do: Events.subscribe_index()
    {:ok, load(socket)}
  end

  def handle_info({:party, _, _, _}, socket), do: {:noreply, load(socket)}

  defp load(socket) do
    {archived, active} = Enum.split_with(Session.all(), & &1.archived)
    ids = Enum.map(active, & &1.id)
    assign(socket, sessions: active, archived: archived, characters: Character.listing(ids))
  end
end
