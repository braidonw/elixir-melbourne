defmodule ElixirMelbourneWeb.CoHost.TalkLive.Form do
  use ElixirMelbourneWeb, :live_view

  alias ElixirMelbourne.Accounts
  alias ElixirMelbourne.Events
  alias ElixirMelbourne.Events.Speaker
  alias ElixirMelbourne.Events.Talk
  alias ElixirMelbourneWeb.MemberAuth

  @impl true
  def mount(params, _session, socket) do
    {:ok,
     socket
     |> assign(:speaker_search, %{})
     |> assign(:rejected_rows, [])
     |> assign(:length_options, Talk.length_options())
     |> apply_action(socket.assigns.live_action, params)}
  end

  defp apply_action(socket, :edit, %{"id" => id}) do
    talk = Events.get_talk!(socket.assigns.current_scope, id)
    talk = %{talk | speakers: Enum.map(talk.speakers, &%{&1 | kind: Speaker.kind(&1)})}

    chosen_members =
      for %{member: %{id: id, display_name: name}} <- talk.speakers, into: %{}, do: {id, name}

    socket
    |> assign(:chosen_members, chosen_members)
    |> assign(:page_title, "Edit Talk")
    |> assign(:event, talk.event)
    |> assign(:talk, talk)
    |> assign(:form, to_form(Events.change_talk(talk)))
  end

  defp apply_action(socket, :new, %{"event_id" => event_id}) do
    event = Events.get_event!(socket.assigns.current_scope, event_id)
    talk = %Talk{event_id: event.id, speakers: [%Speaker{kind: :member}]}

    socket
    |> assign(:chosen_members, %{})
    |> assign(:page_title, "Add Talk")
    |> assign(:event, event)
    |> assign(:talk, talk)
    |> assign(:form, to_form(Events.change_talk(talk)))
  end

  @impl true
  def handle_event("validate", %{"talk" => talk_params}, socket) do
    {socket, talk_params} = resolve_members(socket, talk_params)
    changeset = Events.change_talk(socket.assigns.talk, talk_params)

    {:noreply,
     socket
     |> assign(:speaker_search, %{})
     |> assign(:form, to_form(changeset, action: :validate))}
  end

  def handle_event(
        "search_member",
        %{"_target" => ["talk", "speakers", index, "member_query"]} = params,
        socket
      ) do
    query = get_in(params, ["talk", "speakers", index, "member_query"])

    if String.trim(query) == "" do
      {:noreply, assign(socket, :speaker_search, %{})}
    else
      results = Accounts.search_members(query)
      found = Map.new(results, &{&1.id, &1.display_name})

      {:noreply,
       assign(socket,
         chosen_members: Map.merge(socket.assigns.chosen_members, found),
         speaker_search: %{index => results}
       )}
    end
  end

  def handle_event("save", %{"talk" => talk_params}, socket) do
    {socket, talk_params} = resolve_members(socket, talk_params)
    save_talk(socket, socket.assigns.live_action, talk_params)
  end

  defp resolve_members(socket, %{"speakers" => speakers} = talk_params) when is_map(speakers) do
    known = socket.assigns.chosen_members

    missing =
      for {_index, %{"member_id" => raw}} <- speakers,
          id = parse_member_id(raw),
          not is_map_key(known, id),
          uniq: true,
          do: id

    found = missing |> Accounts.list_confirmed_members() |> Map.new(&{&1.id, &1.display_name})
    chosen_members = Map.merge(known, found)

    rejected =
      for {index, %{"member_id" => raw}} <- speakers,
          raw != "",
          not is_map_key(chosen_members, parse_member_id(raw)),
          do: index

    speakers =
      Map.new(speakers, fn {index, speaker} ->
        if index in rejected,
          do: {index, Map.put(speaker, "member_id", "")},
          else: {index, speaker}
      end)

    {assign(socket, chosen_members: chosen_members, rejected_rows: rejected),
     %{talk_params | "speakers" => speakers}}
  end

  defp resolve_members(socket, talk_params), do: {assign(socket, :rejected_rows, []), talk_params}

  defp parse_member_id(raw) when is_binary(raw) do
    case Integer.parse(raw) do
      {id, ""} when id in 1..9_223_372_036_854_775_807 -> id
      _other -> nil
    end
  end

  defp parse_member_id(_raw), do: nil

  defp save_talk(socket, :edit, talk_params) do
    %{current_scope: scope, talk: talk} = socket.assigns

    case Events.update_talk(scope, talk, talk_params) do
      {:ok, _talk} ->
        {:noreply, saved(socket, "Talk updated.")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}

      {:error, :not_co_host} ->
        {:noreply, MemberAuth.refuse_not_co_host(socket)}
    end
  end

  defp save_talk(socket, :new, talk_params) do
    %{current_scope: scope, event: event} = socket.assigns

    case Events.create_talk(scope, event, talk_params) do
      {:ok, _talk} ->
        {:noreply, saved(socket, "Talk added.")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}

      {:error, :not_co_host} ->
        {:noreply, MemberAuth.refuse_not_co_host(socket)}
    end
  end

  defp saved(socket, message) do
    socket
    |> put_flash(:info, message)
    |> push_navigate(to: ~p"/co-host/events/#{socket.assigns.event.id}")
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <Layouts.co_host_nav active={:events} />
      <section class="flex max-w-2xl flex-col gap-6">
        <div class="flex flex-col gap-1">
          <.link
            navigate={~p"/co-host/events/#{@event.id}"}
            class="inline-flex min-h-11 items-center font-medium"
          >
            <.icon name="hero-arrow-left" class="me-1 size-4" /> {@event.title}
          </.link>
          <h1 class="text-4xl sm:text-5xl">{@page_title}</h1>
        </div>
        <.form for={@form} id="talk-form" phx-change="validate" phx-submit="save">
          <.input field={@form[:title]} type="text" label="Title" />
          <.input field={@form[:abstract]} type="textarea" label="Abstract" rows="8" />
          <.input
            field={@form[:length]}
            type="select"
            label="Length"
            prompt="Choose a length"
            options={@length_options}
          />
          <fieldset id="speakers" class="mt-4 flex flex-col gap-3">
            <legend class="mb-1 font-semibold">Speakers</legend>
            <p
              :for={msg <- Enum.map(@form[:speakers].errors, &translate_error/1)}
              class="text-error"
            >
              {msg}
            </p>
            <.inputs_for :let={speaker} field={@form[:speakers]}>
              <div
                id={"speaker-#{speaker.index}"}
                class="card card-border border-base-300 bg-white"
              >
                <div class="card-body gap-0 p-5">
                  <input type="hidden" name="talk[speakers_sort][]" value={speaker.index} />
                  <% kind = to_string(speaker[:kind].value) %>
                  <% member_id = Ecto.Changeset.get_field(speaker.source, :member_id) %>
                  <% chosen_name = member_id && Map.fetch!(@chosen_members, member_id) %>
                  <% results = Map.get(@speaker_search, to_string(speaker.index)) %>
                  <% member_error =
                    if @form.action != :validate or to_string(speaker.index) in @rejected_rows do
                      Enum.map_join(speaker[:member_id].errors, ", ", &translate_error/1)
                    end %>
                  <fieldset class="mb-3 self-start">
                    <legend class="sr-only">Speaker {speaker.index + 1}</legend>
                    <div class="join">
                      <input
                        :for={{value, label} <- [{"member", "Member"}, {"guest", "Guest"}]}
                        id={"speaker-kind-#{speaker.index}-#{value}"}
                        type="radio"
                        name={speaker[:kind].name}
                        value={value}
                        checked={kind == value}
                        aria-label={label}
                        class="btn join-item"
                      />
                    </div>
                  </fieldset>
                  <div :if={kind == "member"} class="flex flex-col gap-2">
                    <input type="hidden" name={speaker[:member_id].name} value={member_id} />
                    <div :if={member_id} class="flex items-center gap-3">
                      <span id={"speaker-chosen-#{speaker.index}"} class="font-medium">
                        {chosen_name}
                      </span>
                      <button
                        id={"speaker-clear-#{speaker.index}"}
                        type="button"
                        name={speaker[:member_id].name}
                        value=""
                        aria-label={"Change Speaker, currently #{chosen_name}"}
                        phx-click={JS.dispatch("change")}
                        class="btn btn-ghost btn-sm"
                      >
                        Change
                      </button>
                    </div>
                    <div :if={is_nil(member_id)} class="flex flex-col gap-2">
                      <label for={"speaker-search-#{speaker.index}"} class="font-semibold">
                        Find a Member
                      </label>
                      <input
                        id={"speaker-search-#{speaker.index}"}
                        type="text"
                        name={speaker[:member_query].name}
                        value={speaker[:member_query].value}
                        maxlength="80"
                        autocomplete="off"
                        aria-invalid={member_error not in [nil, ""] && "true"}
                        aria-describedby={
                          member_error not in [nil, ""] && "speaker-member-error-#{speaker.index}"
                        }
                        placeholder="Start typing a name"
                        phx-change="search_member"
                        phx-debounce="300"
                        class="input w-full"
                      />
                      <ul
                        :if={results}
                        id={"speaker-results-#{speaker.index}"}
                        class="menu menu-sm w-full rounded-box bg-base-200 p-1"
                      >
                        <li
                          :for={result <- results}
                          id={"speaker-result-#{speaker.index}-#{result.id}"}
                        >
                          <button
                            type="button"
                            name={speaker[:member_id].name}
                            value={result.id}
                            phx-click={JS.dispatch("change")}
                          >
                            {result.display_name}
                          </button>
                        </li>
                        <li
                          :if={results == []}
                          id={"speaker-no-results-#{speaker.index}"}
                          class="px-3 py-2"
                        >
                          No Members found
                        </li>
                      </ul>
                    </div>
                    <p
                      :if={member_error not in [nil, ""]}
                      id={"speaker-member-error-#{speaker.index}"}
                      class="text-error"
                    >
                      {member_error}
                    </p>
                  </div>
                  <div :if={kind == "guest"}>
                    <.input field={speaker[:name]} type="text" label="Guest name" />
                    <.input
                      field={speaker[:link_url]}
                      type="url"
                      label="Guest link (https, optional)"
                    />
                  </div>
                  <button
                    id={"remove-speaker-#{speaker.index}"}
                    type="button"
                    name="talk[speakers_drop][]"
                    value={speaker.index}
                    phx-click={JS.dispatch("change")}
                    class="btn btn-outline btn-sm mt-2 self-start"
                  >
                    Remove Speaker
                  </button>
                </div>
              </div>
            </.inputs_for>
            <input type="hidden" name="talk[speakers_drop][]" />
            <button
              id="add-speaker"
              type="button"
              name="talk[speakers_sort][]"
              value="new"
              phx-click={JS.dispatch("change")}
              class="btn btn-outline self-start"
            >
              <.icon name="hero-plus" /> Add Speaker
            </button>
          </fieldset>
          <div class="mt-6 flex flex-wrap gap-3">
            <button type="submit" phx-disable-with="Saving..." class="btn btn-primary">
              Save Talk
            </button>
            <.link navigate={~p"/co-host/events/#{@event.id}"} class="btn btn-ghost">
              Cancel
            </.link>
          </div>
        </.form>
      </section>
    </Layouts.app>
    """
  end
end
