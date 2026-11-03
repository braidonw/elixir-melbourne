defmodule ElixirMelbourneWeb.CodeOfConductLive do
  use ElixirMelbourneWeb, :live_view

  @impl true
  def mount(_params, _session, socket) do
    {:ok, assign(socket, :page_title, "Code of conduct")}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <article class="flex max-w-2xl flex-col gap-4 leading-relaxed">
        <h1 class="text-4xl sm:text-5xl">Code of conduct</h1>

        <h2 class="mt-4 text-2xl">Our pledge</h2>
        <p>
          Elixir Melbourne is a free monthly meetup for anyone who writes, learns or is curious about Elixir. We want every Event to be welcoming, friendly and safe for everyone, whatever your gender, gender identity and expression, age, sexual orientation, disability, physical appearance, body size, race, ethnicity, religion (or lack of it) or technology choices.
        </p>

        <h2 class="mt-4 text-2xl">Where it applies</h2>
        <p>
          This code applies to everyone taking part, including speakers, Members, Co-hosts, sponsors and guests. It covers:
        </p>
        <ul class="list-disc space-y-1 pl-6">
          <li>
            Events, including the venue, the breaks and any gathering before or after the talks
          </li>
          <li>The live stream and its chat</li>
          <li>This site</li>
          <li>Any other community space run under the Elixir Melbourne name</li>
        </ul>

        <h2 class="mt-4 text-2xl">What we expect</h2>
        <p>
          Be kind. Be patient with people who are new to Elixir or new to the group. Listen when others are speaking. Give feedback on ideas, not on people. If someone asks you to stop, stop.
        </p>

        <h2 class="mt-4 text-2xl">What we do not accept</h2>
        <p>We do not tolerate harassment in any form. Harassment includes:</p>
        <ul class="list-disc space-y-1 pl-6">
          <li>
            Offensive comments or jokes about gender, gender identity and expression, age, sexual orientation, disability, physical appearance, body size, race, ethnicity or religion
          </li>
          <li>Sexual images or language in talks, slides, demos or on the stream</li>
          <li>Deliberate intimidation, stalking or following</li>
          <li>Photographing or recording someone who has asked you not to</li>
          <li>Repeatedly disrupting a talk or any other part of an Event</li>
          <li>Unwelcome physical contact or sexual attention</li>
        </ul>
        <p>This applies to everyone, including sponsors and Co-hosts.</p>

        <h2 class="mt-4 text-2xl">What Co-hosts may do</h2>
        <p>
          Co-hosts may take whatever action they think is needed to keep an Event safe and welcoming. That includes:
        </p>
        <ul class="list-disc space-y-1 pl-6">
          <li>Warning you</li>
          <li>Asking you to leave the Event</li>
          <li>Removing you from the stream chat or from the site</li>
          <li>Asking you not to come back</li>
        </ul>
        <p>If a Co-host asks you to stop, stop straight away.</p>

        <h2 class="mt-4 text-2xl">How to report</h2>
        <p>
          If someone makes you feel unsafe or unwelcome, or you see it happen to someone else, tell any Co-host on the night. Afterwards, message any Co-host directly. Co-hosts will listen, take your report seriously and keep it confidential. If you want, we will help you contact venue security or the police, and help you feel safe for the rest of the Event.
        </p>

        <h2 class="mt-4 text-2xl">Attribution</h2>
        <p>
          Adapted from the Conference Code of Conduct (confcodeofconduct.com), licensed under CC BY 3.0.
        </p>
      </article>
    </Layouts.app>
    """
  end
end
