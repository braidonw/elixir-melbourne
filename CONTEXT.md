# Elixir Melbourne

The website for the Elixir Melbourne meetup. It lists events, takes RSVPs, archives talks and helps members meet each other.

## Language

### Events

**Event**:
A single meetup night at a set time and place, with zero or more Talks. It is a Draft, Published or Cancelled.
_Avoid_: Meetup, session, gathering

**Draft Event**:
An Event visible only to co-hosts while they prepare it.

**Published Event**:
An Event visible to everyone and open for RSVPs until it starts.
_Avoid_: Live, announced

**Cancelled Event**:
A previously Published Event that will not go ahead. It stays visible with a notice.

**Upcoming Event** / **Past Event**:
A Published or Cancelled Event whose end time is still ahead, or has passed. Derived from time, never stored.

**Next Event**:
The earliest Upcoming Event that is Published.

**Venue**:
A physical place that hosts Events, reused across them, with an address and access notes.
_Avoid_: Location, space

**Hybrid Event**:
An Event at a Venue that also carries a stream link for people watching remotely.
_Avoid_: Online event, livestream

**RSVP**:
A Member's answer to whether they will attend an Event: Going, Maybe or Not going. Events have no capacity cap and no waitlist.
_Avoid_: Registration, booking, ticket

**Talk**:
A presentation given at an Event by one or more Speakers. Talks are what the archive lists.
_Avoid_: Presentation, session, lightning talk (as a separate type)

**Speaker**:
A person giving a Talk. Either a linked Member or a guest entered by a co-host with a name and optional links.
_Avoid_: Presenter
