defmodule DoodlexWeb.ErrorJSONTest do
  use DoodlexWeb.ConnCase, async: true

  @tag priority: :p4
  test "renders 404" do
    assert DoodlexWeb.ErrorJSON.render("404.json", %{}) == %{errors: %{detail: "Not Found"}}
  end

  @tag priority: :p4
  test "renders 500" do
    assert DoodlexWeb.ErrorJSON.render("500.json", %{}) ==
             %{errors: %{detail: "Internal Server Error"}}
  end
end
