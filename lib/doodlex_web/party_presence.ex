defmodule DoodlexWeb.PartyPresence do
  use Phoenix.Presence, otp_app: :doodlex, pubsub_server: Doodlex.PubSub
end
