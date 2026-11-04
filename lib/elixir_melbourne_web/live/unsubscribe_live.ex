defmodule ElixirMelbourneWeb.UnsubscribeLive do
  use ElixirMelbourneWeb, :live_view

  alias ElixirMelbourne.Accounts

  @impl true
  def mount(params, _session, socket) do
    status = if connected?(socket), do: unsubscribe(params["token"]), else: :pending

    {:ok, socket |> assign(:page_title, "Unsubscribe") |> assign(:status, status)}
  end

  defp unsubscribe(token) do
    case Accounts.unsubscribe(token) do
      {:ok, _member, kind} -> kind
      {:error, :invalid} -> :invalid
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <section class="flex max-w-xl flex-col items-start gap-6">
        <h1 class="text-4xl sm:text-5xl">Unsubscribe</h1>
        <p :if={@status == :pending} id="unsubscribe-pending" class="text-muted">
          Unsubscribing...
        </p>
        <p :if={@status == :announcements} id="unsubscribe-done" class="text-lg">
          You will no longer get Announcements.
        </p>
        <p :if={@status == :reminders} id="unsubscribe-done" class="text-lg">
          You will no longer get Reminders.
        </p>
        <p :if={@status == :invalid} id="unsubscribe-invalid" class="text-muted">
          That link is not valid.
        </p>
        <.link
          :if={@status != :pending}
          id="unsubscribe-preferences-link"
          navigate={~p"/profile"}
          class="btn btn-primary"
        >
          Manage your email preferences
        </.link>
      </section>
    </Layouts.app>
    """
  end
end
