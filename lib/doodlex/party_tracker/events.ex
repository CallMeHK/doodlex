defmodule Doodlex.PartyTracker.Events do
  @moduledoc "Post-commit invalidations. Receivers, including the writer, load current rows."
  alias Phoenix.PubSub
  @index "party:index"
  @indexed [
    :session_created,
    :session_updated,
    :character_created,
    :profile_updated,
    :character_deleted,
    :character_restored
  ]

  def subscribe(id), do: PubSub.subscribe(Doodlex.PubSub, topic(id))
  def subscribe_index, do: PubSub.subscribe(Doodlex.PubSub, @index)

  def publish(_id, nil), do: :ok

  def publish(id, {kind, cid}) do
    event = {:party, kind, id, cid}
    PubSub.broadcast(Doodlex.PubSub, topic(id), event)
    if kind in @indexed, do: PubSub.broadcast(Doodlex.PubSub, @index, event)
    :ok
  end

  defp topic(id), do: "session:#{String.downcase(id)}"
end
