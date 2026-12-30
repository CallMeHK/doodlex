defmodule DoodlexWeb.ErrorHTMLTest do
  use DoodlexWeb.ConnCase, async: true

  # Bring render_to_string/4 for testing custom views
  import Phoenix.Template

  @tag priority: :p3
  test "renders 404.html" do
    assert render_to_string(DoodlexWeb.ErrorHTML, "404", "html", []) == "Not Found"
  end

  @tag priority: :p3
  test "renders 500.html" do
    assert render_to_string(DoodlexWeb.ErrorHTML, "500", "html", []) == "Internal Server Error"
  end
end
