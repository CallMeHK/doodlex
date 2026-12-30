defmodule DoodlexWeb.HomeControllerTest do
  use DoodlexWeb.ConnCase

  @tag priority: :p0
  test "GET /", %{conn: conn} do
    conn = get(conn, ~p"/")
    assert html_response(conn, 200) =~ "I'm a fullstack"
  end
end
