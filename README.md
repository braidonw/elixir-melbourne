# Elixir Melbourne

The website for the Elixir Melbourne meetup. Planning lives in the issue labelled `wayfinder:map`.

## First Co-host

After the first deploy, the first Co-host signs in with GitHub, then runs this from the container terminal with their email. They can grant the flag to other Members from the Co-host pages.

    /app/bin/elixir_melbourne eval 'ElixirMelbourne.Release.grant_co_host("someone@example.com")'
