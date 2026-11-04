defmodule ElixirMelbourneWeb.ProfileLive do
  use ElixirMelbourneWeb, :live_view

  alias ElixirMelbourne.Accounts
  alias ElixirMelbourne.Accounts.Scope

  @impl true
  def mount(_params, _session, socket) do
    member = socket.assigns.current_scope.member

    {:ok,
     socket
     |> assign(:page_title, "Your profile")
     |> assign(:form, to_form(Accounts.change_profile(member), as: :member))
     |> assign_preferences_form(member)}
  end

  defp assign_preferences_form(socket, member) do
    form = to_form(Accounts.change_email_preferences(member), as: :email_preferences)
    assign(socket, :preferences_form, form)
  end

  @impl true
  def handle_event("validate", %{"member" => params}, socket) do
    changeset = Accounts.change_profile(socket.assigns.current_scope.member, params)
    {:noreply, assign(socket, :form, to_form(changeset, as: :member, action: :validate))}
  end

  def handle_event("save", %{"member" => params}, socket) do
    case Accounts.update_profile(socket.assigns.current_scope, params) do
      {:ok, member} ->
        {:noreply,
         socket
         |> assign(:current_scope, Scope.for_member(member))
         |> assign(:form, to_form(Accounts.change_profile(member), as: :member))
         |> put_flash(:info, "Profile saved.")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, :form, to_form(changeset, as: :member))}

      {:error, :member_left} ->
        {:noreply, redirect(socket, to: ~p"/")}
    end
  end

  def handle_event("save_preferences", %{"email_preferences" => params}, socket) do
    case Accounts.update_email_preferences(socket.assigns.current_scope, params) do
      {:ok, member} ->
        {:noreply,
         socket
         |> assign(:current_scope, Scope.for_member(member))
         |> assign_preferences_form(member)
         |> put_flash(:info, "Email preferences saved.")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, :preferences_form, to_form(changeset, as: :email_preferences))}

      {:error, :member_left} ->
        {:noreply, redirect(socket, to: ~p"/")}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <section class="flex max-w-2xl flex-col gap-6">
        <h1 class="text-4xl sm:text-5xl">Your profile</h1>
        <.link id="my-proposals-link" navigate={~p"/proposals"} class="font-semibold">
          My proposals
        </.link>
        <.form for={@form} id="profile-form" phx-change="validate" phx-submit="save">
          <.input field={@form[:display_name]} type="text" label="Display name" />
          <.input field={@form[:role]} type="text" label="Role" />
          <.input field={@form[:company]} type="text" label="Company" />
          <.input field={@form[:github_url]} type="url" label="GitHub" />
          <.input field={@form[:linkedin_url]} type="url" label="LinkedIn" />
          <.input field={@form[:social_url]} type="url" label="Bluesky or Mastodon" />
          <.input field={@form[:website_url]} type="url" label="Website" />
          <fieldset class="fieldset mt-4">
            <legend class="fieldset-legend">What are you open to?</legend>
            <.input field={@form[:hiring]} type="checkbox" label="Hiring" />
            <.input field={@form[:looking_for_work]} type="checkbox" label="Looking for work" />
            <.input field={@form[:happy_to_mentor]} type="checkbox" label="Happy to mentor" />
            <.input field={@form[:open_to_speaking]} type="checkbox" label="Open to speaking" />
          </fieldset>
          <div class="mt-4 flex flex-col gap-1">
            <.input
              field={@form[:visible]}
              type="checkbox"
              class="toggle toggle-primary"
              label="Show my profile to other Members"
            />
            <p class="text-sm text-muted">
              Controls whether you appear in the Attendee List and the Member Directory.
            </p>
          </div>
          <button type="submit" phx-disable-with="Saving..." class="btn btn-primary mt-6">
            Save profile
          </button>
        </.form>
        <.form
          for={@preferences_form}
          id="email-preferences"
          phx-submit="save_preferences"
          class="flex flex-col gap-4"
        >
          <h2 class="text-2xl">Email</h2>
          <.input
            field={@preferences_form[:announcements]}
            type="checkbox"
            class="toggle toggle-primary"
            label="Announcements of new Events"
          />
          <.input
            field={@preferences_form[:reminders]}
            type="checkbox"
            class="toggle toggle-primary"
            label="Reminders the day before an Event I've RSVPed Going or Maybe to"
          />
          <button
            id="save-email-preferences"
            type="submit"
            phx-disable-with="Saving..."
            class="btn btn-primary self-start"
          >
            Save email preferences
          </button>
        </.form>
        <section id="leave-section" class="flex flex-col gap-4 border-t border-base-300 pt-6">
          <h2 class="text-2xl">Leave Elixir Melbourne</h2>
          <p>
            Leaving removes your name, email, profile, links and Statuses, your proposals that are not scheduled, and your sign-in. Your RSVPs stay as anonymous counts, and Talks you gave stay up under the name you have now. You can sign up again later as a new Member.
          </p>
          <p>
            A Co-host can replace your name on a Talk if you ask them. Old copies stay in our backups for 30 days.
          </p>
          <.form for={%{}} action={~p"/account"} method="delete" id="leave-form">
            <button
              id="leave-site"
              type="submit"
              class="btn btn-error btn-outline"
              data-confirm="Leave Elixir Melbourne? This cannot be undone."
            >
              Leave Elixir Melbourne
            </button>
          </.form>
        </section>
      </section>
    </Layouts.app>
    """
  end
end
