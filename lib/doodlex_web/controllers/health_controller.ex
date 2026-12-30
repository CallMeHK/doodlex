defmodule DoodlexWeb.HealthController do
  use DoodlexWeb, :controller

  # A version-only change must also invalidate incremental builds.
  @external_resource Path.expand("../../../VERSION", __DIR__)

  plug :accepts, ["html"]
  plug :put_secure_browser_headers

  def index(conn, _params) do
    healthy = database_available?()

    conn
    |> put_resp_header("cache-control", "no-store")
    |> put_status(if(healthy, do: :ok, else: :service_unavailable))
    |> render(:index,
      layout: false,
      healthy: healthy,
      version: to_string(Application.spec(:doodlex, :vsn)),
      checked_at: DateTime.utc_now(:second)
    )
  end

  defp database_available? do
    match?(
      {:ok, _},
      Doodlex.Repo.query("SELECT 1 FROM sessions LIMIT 1", [], timeout: 1_000, log: false)
    )
  rescue
    _ in [RuntimeError, DBConnection.ConnectionError] -> false
  catch
    :exit, _ -> false
  end
end
