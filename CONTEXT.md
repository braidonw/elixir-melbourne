# Elixir Melbourne

The website for the Elixir Melbourne meetup. It lists events, takes RSVPs, archives talks and helps members meet each other.

## Language

### Members

**Member**:
A person with an account on the site. Has a display name and an optional profile.
_Avoid_: User, attendee, account

**Co-host**:
A Member who can also manage Events, Venues, Talks and Members. All Co-hosts have equal power.
_Avoid_: Admin, organiser, host

**Visible Member**:
A Member who has chosen to show their profile to other signed-in Members. Members are hidden by default.
_Avoid_: Public profile

**Status**:
A flag a Member sets on their profile to say what they're open to: Hiring, Looking for work, Happy to mentor or Open to speaking.
_Avoid_: Tag, badge

**Attendee List**:
The Visible Members who RSVPed Going or Maybe to an Event, shown to signed-in Members. Hidden Members count toward the totals only.

**Member Directory**:
The browsable list of Visible Members, shown to signed-in Members.
_Avoid_: Community page, people

**Former Member**:
A Member who deleted their account. Their personal data is scrubbed but their RSVPs still count toward past Events.
_Avoid_: Deleted user

### Events

**Event**:
A single meetup night at a set time and place, with zero or more Talks. It is a Draft, Published or Cancelled.
_Avoid_: Meetup, session, gathering

**Draft Event**:
An Event visible only to Co-hosts while they prepare it, except that a Member linked as a Speaker sees their own Talk on it.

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

**Announcement**:
The email sent once to Members when an Event is Published. Members can switch Announcements off.
_Avoid_: Newsletter, blast

**Reminder**:
The email sent the day before an Event to Members who RSVPed Going or Maybe. Members can switch Reminders off.

**Talk**:
A presentation given at an Event by one or more Speakers. Talks are what the archive lists.
_Avoid_: Presentation, session, lightning talk (as a separate type)

**Proposal**:
A Member's offer to give a Talk, private to its author and Co-hosts. It is Submitted, Accepted, Scheduled, Declined or Withdrawn. Scheduling turns it into a Talk at an Event.
_Avoid_: CFP, submission, pitch

**Speaker**:
A person giving a Talk. Either a linked Member or a guest entered by a Co-host with a name and optional links. A Member who leaves becomes a guest Speaker under their name.
_Avoid_: Presenter
