defmodule DomexWeb.DashboardLiveTest do
  use DomexWeb.ConnCase
  import Phoenix.LiveViewTest

  alias Domex.Device.Shadow
  alias Domex.PubSub

  setup do
    for %Shadow{id: id} <- Domex.list_devices() do
      Domex.remove_device(id)
    end

    :ok
  end

  test "renders dashboard with title and action buttons", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")
    assert has_element?(view, "header .appbar-brand", "Domex")

    assert has_element?(
             view,
             ".appbar-brand[href='/'] svg[data-icon='brand:domex'][aria-hidden='true']"
           )

    assert has_element?(view, "header", "Local Hub")
    assert has_element?(view, "#btn-discover", "Discover")
    assert has_element?(view, "#btn-add-device", "Add Device")
    assert has_element?(view, "#btn-discover svg[data-icon='ui:search'][aria-hidden='true']")
    assert has_element?(view, "#btn-add-device svg[data-icon='ui:add']")
  end

  test "real-time push updates via PubSub without polling", %{conn: conn} do
    id = "live_test_bulb_#{:erlang.unique_integer([:positive])}"

    {:ok, _shadow} =
      Domex.add_device(%{
        id: id,
        name: "Desk Study Lamp",
        type: :light,
        adapter: Domex.Adapter.YeelightLan,
        host: "192.168.1.150",
        port: 55443
      })

    {:ok, view, _html} = live(conn, ~p"/")
    assert has_element?(view, "svg[data-icon='ui:lightbulb'] ~ h2", "Lighting")

    assert has_element?(
             view,
             "#light-#{id}:has(svg[data-icon='ui:lightbulb']) h3",
             "Desk Study Lamp"
           )

    assert has_element?(
             view,
             "#light-#{id} span:has(svg[data-icon='ui:flame'])",
             "Color Temperature"
           )

    # Now broadcast a shadow update via PubSub
    updated_shadow = %Shadow{
      id: id,
      name: "Desk Study Lamp",
      type: :light,
      adapter: Domex.Adapter.YeelightLan,
      host: "192.168.1.150",
      port: 55443,
      online?: true,
      power: true,
      brightness: 92,
      color_temp: 4500
    }

    PubSub.broadcast_shadow(updated_shadow)

    # Rendered view should reflect the push update immediately
    assert render(view) =~ "92%"
    assert render(view) =~ "4500K"
    assert render(view) =~ "Online"

    Domex.remove_device(id)
  end

  test "navigates to device detail page", %{conn: conn} do
    id = "live_test_ac_#{:erlang.unique_integer([:positive])}"

    {:ok, _shadow} =
      Domex.add_device(%{
        id: id,
        name: "Master Bedroom AC",
        type: :climate,
        adapter: Domex.Adapter.MideaDevice,
        host: "192.168.1.180",
        port: 6444
      })

    {:ok, dashboard, _html} = live(conn, ~p"/")

    assert has_element?(
             dashboard,
             "svg[data-icon='ui:air-conditioner'] ~ h2",
             "Climate & Heating"
           )

    {:ok, view, _html} =
      dashboard
      |> element("a[aria-label='Details for Master Bedroom AC']")
      |> render_click()
      |> follow_redirect(conn, ~p"/devices/#{id}")

    assert has_element?(
             view,
             "#ac-#{id}:has(svg[data-icon='ui:air-conditioner']) h3",
             "Master Bedroom AC"
           )

    assert has_element?(view, "#ac-#{id}", "Operating Mode")
    assert has_element?(view, "#ac-#{id}", "Fan Speed")
    assert has_element?(view, "#ac-#{id}", "192.168.1.180:6444")

    for {mode, label, icon} <- [
          {:cool, "Cool", "ui:snowflake"},
          {:heat, "Heat", "ui:flame"},
          {:auto, "Auto", "ui:sync"},
          {:dry, "Dry", "ui:humidity"},
          {:fan, "Fan", "ui:fan"}
        ] do
      button = "#ac-#{id} button[phx-value-mode='#{mode}']"
      assert has_element?(view, "#{button}:has(svg[data-icon='#{icon}'])", label)
    end

    assert has_element?(view, "#btn-temp-inc-#{id}[aria-label] svg[data-icon='ui:add']")
    assert has_element?(view, "#btn-temp-dec-#{id}[aria-label] svg[data-icon='ui:minus']")

    Domex.remove_device(id)
  end

  test "clicking Discover button triggers discovery and shows flash notification", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    assert has_element?(view, "#btn-discover")
    render_click(element(view, "#btn-discover"))

    assert has_element?(
             view,
             "#flash-group el-dm-alert",
             "Discovery sweep broadcasted to local network"
           )

    assert has_element?(
             view,
             "#flash-group el-dm-alert > svg[slot='icon'][data-icon='ui:info-circle']"
           )
  end

  test "clicking Add Device button opens and closes the add device modal", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    refute has_element?(view, "#add-device-form")

    assert has_element?(view, "#btn-add-device")
    render_click(element(view, "#btn-add-device"))

    assert has_element?(view, "#add-device-form")
    assert has_element?(view, "#btn-modal-close[aria-label] svg[data-icon='ui:close']")
    assert has_element?(view, "#btn-modal-cancel")
    assert has_element?(view, "#btn-modal-submit")

    render_click(element(view, "#btn-modal-close"))
    refute has_element?(view, "#add-device-form")

    # Re-open and close with cancel button
    render_click(element(view, "#btn-add-device"))
    assert has_element?(view, "#add-device-form")

    render_click(element(view, "#btn-modal-cancel"))
    refute has_element?(view, "#add-device-form")
  end

  test "empty state Scan Network and Add Manually buttons work", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    assert has_element?(view, "#btn-empty-scan")
    render_click(element(view, "#btn-empty-scan"))
    assert render(view) =~ "Discovery sweep broadcasted to local network"

    assert has_element?(view, "#btn-empty-add")
    render_click(element(view, "#btn-empty-add"))
    assert has_element?(view, "#add-device-form")

    render_click(element(view, "#btn-modal-close"))
    refute has_element?(view, "#add-device-form")
  end

  test "submitting add device form creates device and closes modal", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    render_click(element(view, "#btn-add-device"))
    assert has_element?(view, "#add-device-form")

    new_id = "test_form_lamp_#{:erlang.unique_integer([:positive])}"

    render_submit(element(view, "#add-device-form"), %{
      "device" => %{
        "id" => new_id,
        "name" => "Corner Reading Lamp",
        "type" => "light",
        "adapter" => "Domex.Adapter.YeelightLan",
        "host" => "192.168.1.199",
        "port" => "55443"
      }
    })

    refute has_element?(view, "#add-device-form")
    assert render(view) =~ "Corner Reading Lamp"
    assert render(view) =~ "Device &#39;Corner Reading Lamp&#39; created"

    Domex.remove_device(new_id)
  end
end
