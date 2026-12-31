defmodule DoodlexWeb.UpgradeTest do
  use DoodlexWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  @tag priority: :p1
  test "field errors appear only after the input is used" do
    render = fn params ->
      form = Phoenix.Component.to_form(params, as: :user, errors: [email: {"invalid", []}])
      render_component(&DoodlexWeb.CoreComponents.input/1, field: form[:email])
    end

    refute render.(%{"email" => "", "_unused_email" => ""}) =~ "invalid"
    assert render.(%{"email" => "x"}) =~ "invalid"
  end

  @tag priority: :p1
  test "the compiled résumé keeps both PDF links and the download name", %{conn: conn} do
    html = conn |> get(~p"/resume") |> html_response(200)
    assert length(Regex.scan(~r|href="/markdown/resume.pdf"|, html)) == 2
    assert html =~ ~s(download="resume_tyler_gregg.pdf")
    assert html =~ "Westminster College"
    assert html =~ ~s(href="mailto:tyler.gregg.ma@gmail.com")
  end
end
