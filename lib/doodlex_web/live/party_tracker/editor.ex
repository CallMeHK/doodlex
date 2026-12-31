defmodule DoodlexWeb.PartyTracker.Editor do
  @moduledoc "Refresh clean forms while preserving drafts and their original revision."
  use Phoenix.Component
  alias Doodlex.PartyTracker.Revision

  def load(socket, fields, form) do
    assign(socket,
      revision: Revision.of(fields),
      dirty: false,
      conflict: false,
      form: form,
      errors: {:no_submit, ""}
    )
  end

  def sync(socket, fields, build) do
    revision = Revision.of(fields)

    cond do
      socket.assigns.dirty -> assign(socket, conflict: revision != socket.assigns.revision)
      revision == socket.assigns.revision -> socket
      true -> load(socket, fields, build.(fields))
    end
  end

  def draft(%{assigns: %{method: :create}} = socket, _), do: socket

  def draft(socket, params) do
    original = Map.get(params, "revision", socket.assigns.revision)

    assign(socket,
      dirty: true,
      revision: original,
      conflict: socket.assigns.conflict or original != socket.assigns.revision
    )
  end

  def guard_fields(assigns) do
    ~H"""
    <input type="hidden" name="revision" value={@revision} />
    <p :if={@conflict} role="alert">
      Another player saved changes. Copy any draft text you want to keep, then
      <button type="button" phx-click="reload-editor">discard draft and reload</button>
    </p>
    """
  end
end
