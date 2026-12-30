defmodule DoodlexWeb.HealthControllerTest do
  use DoodlexWeb.ConnCase

  @tag priority: :p0
  test "renders a public, uncached status page", %{conn: conn} do
    conn = get(conn, ~p"/health")
    body = html_response(conn, 200)

    assert get_resp_header(conn, "cache-control") == ["no-store"]
    assert body =~ "All systems operational"
    assert body =~ "Connected"
    assert body =~ "Check again"
    assert body =~ "UTC"
  end

  @tag priority: :p1
  test "still renders when the database is unavailable", %{conn: conn} do
    # Dynamic repo selection is local to this test process.
    Doodlex.Repo.put_dynamic_repo(:offline_repo)
    response = get(conn, ~p"/health")
    assert get_resp_header(response, "cache-control") == ["no-store"]
    body = html_response(response, 503)

    assert body =~ "Service disruption"
    assert body =~ "Unavailable"
    refute body =~ "offline_repo"
  end
end
