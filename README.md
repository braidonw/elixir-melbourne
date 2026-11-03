# Elixir Melbourne

The website for the Elixir Melbourne meetup. Planning lives in the issue labelled `wayfinder:map`.

## First Co-host

After the first deploy, a Member signs in with GitHub, then grant them the Co-host flag from the container terminal. They can grant the flag to other Members from the Co-host pages.

    /app/bin/elixir_melbourne eval 'ElixirMelbourne.Release.grant_co_host("someone@example.com")'
