# The Missing Letter, written out

This is the episode as data. The authoritative file is
`data/episodes/the_missing_letter.json`; this document explains what the data means
and why each part is there.

One day. Thursday, 07:00 to 21:00, which is t=0 to t=50400 in integer seconds (docs/07 D1).
Wall-clock times below are t in minutes after 07:00.

## The premise the player is given

A registered letter from Mariam's brother reached the community hall on Wednesday.
Mariam expects it this morning. She is in the yard with the washing, waiting for the
hall to open.

That is all. The player is told what Mariam expects, not what happened.

## What actually happened

| When | What | Who |
|---|---|---|
| Tue | Tarek posts a registered letter to Mariam, care of the hall | Tarek, offstage |
| Wed 16:40 | The courier delivers it. Yusra signs | Yusra |
| Wed 18:40 | Abdo moves the tray into the cupboard because the floor is wet | Abdo |
| Thu 08:10 | Yusra looks in the tray. Empty | Yusra |
| Thu 08:10 | Yusra tells nobody, and starts phoning the courier | Yusra |
| Thu 09:41 | Sami comes for the ladder, sees the envelope, takes it | Sami |
| Thu 09:41 | Rasha, awake at her window, sees a young man leave with something flat | Rasha |
| Thu 11:30 | Rasha mentions it in the shop. Nabil hears a different story | Rasha, Nabil |
| Thu 11:30 | Nabil asks Sami what he was doing in the hall. Sami says nothing and hides the letter behind the crates | Nabil, Sami |
| Thu 12:30 | Sami asks Abdo about the tray. Abdo remembers moving it | Sami, Abdo |
| Thu 16:20 | Rasha, down in the back room looking for what the boy was carrying, opens the envelope behind the crates | Rasha |
| Thu 19:00 | The meeting opens on the roof quote | everyone |
| Thu 19:00 | Mariam asks the room where her brother's letter is. The loss stops being private | Mariam |
| Thu 20:30 | In the emptied yard, Rasha gives Mariam the envelope she found in the back room. Mariam reads it there | Rasha, Mariam |

The hiding is not tied to the 17:00 setup beat. The rule has no time term, so it happens
the minute Nabil has asked him, and the letter is behind the crates from then on.

Three innocent displacements and one lie of omission. Nobody steals anything. The loss
becomes public at the meeting, because Mariam asks in the room: until then only Yusra knew,
and only Yusra could have been blamed for it.

## Who knows what at 07:00

Generated from the belief rows in the episode file. A belief is a value held at a
confidence; the fact is the truth. Where the two disagree, the resident is wrong.

| Resident | Believes | At | Truth | Right |
|---|---|---|---|---|
| Mariam | f_mariam_brother | 1000 | true | yes |
| Mariam | f_hall_bill_paid | 1000 | true | yes |
| Mariam | f_mariam_wrote_twice | 1000 | true | yes |
| Mariam | f_letter_posted | 500 | true | yes |
| Mariam | f_yusra_lied | 700 | false | no |
| Yusra | f_letter_arrived | 950 | true | yes |
| Yusra | f_letter_missing | 900 | false | no |
| Yusra | f_referral_lost | 700 | true | yes |
| Nabil | f_sublease | 1000 | true | yes |
| Nabil | f_supplier_debt | 1000 | true | yes |
| Nabil | f_nabil_debt | 900 | true | yes |
| Nabil | f_tarek_share | 800 | false | no |
| Nabil | f_letter_content | 600 | a claim on the shop, from Tarek, t | no |
| Sami | f_sublease | 900 | true | yes |
| Sami | f_mariam_brother | 800 | true | yes |
| Sami | f_sami_took | 1000 | false | no |
| Ustaz | f_abdo_eyes | 1000 | true | yes |
| Ustaz | f_mariam_brother | 900 | true | yes |
| Ustaz | f_tray_important | 700 | false | no |
| Ustaz | f_tray_moved | 1000 | false | no |
| Dr. | f_abdo_eyes | 950 | true | yes |
| Dr. | f_clinic_funding | 1000 | true | yes |
| Rasha | f_nabil_debt | 950 | true | yes |
| Rasha | f_sublease | 500 | true | yes |
| Rasha | f_sami_took | 400 | false | no |
| Dr. | f_referral_cause | 800 | Yusra lost it through carelessness | no |

Eight of these are wrong on purpose. Each wrong belief is load-bearing for a
different link in the chain, which is why the episode has four small mysteries
that happen to share a letter.


## The four interventions


## How the episode is scored

At 21:00 the simulation evaluates twelve outcome predicates and writes them to episode
state. The state they read is declared in the episode's `outcome_state`, because a flag the
result depends on and a flag nobody wants look identical in the rules file, and the tidy-up
that deletes one deletes the other. Nothing about them is scripted: each is a query over the world, such as whether
Mariam holds the letter, how many residents believe Sami took it at 600 or better, what
the roof vote was, and whether Mariam and her brother ended up closer.

The player picked an objective at 07:00, or picked none. Each objective names the
predicates that count for it and the direction. The same run scores differently under
"get her the letter quietly" and under "find out what happened", which is what the
episode format means by evaluating against the player's stated objective.

Three outcome families are signatures over those predicates. When more than one signature
matches, the episode's `family_precedence` decides which one is primary, in the order it
lists, and the rest are reported as secondary, so the summary can say that this was mostly
one story with a trace of another. The order is authored rather than derived from how many
terms a signature carries: a precedence nobody can read off the data is a precedence nobody
can argue with when it disagrees with them. Public sorting sits ahead of nothing-happens on
purpose, because a run where the chain drops before Rasha looks can still end with the room
naming the boy, and a day where three people named him is not a day where nothing happened.

### A. The letter arrives late

Signature: Mariam has it, and no more than one person knows who took it.

This is the family a plain run lands in, and it lands there through the chain rather than by
arrangement. Rasha sees the boy cross the yard at 09:41, the sight goes round the shop, Nabil
asks him about the hall, and the envelope ends up behind the crates in the back room. She is
alone in that room at 16:20 and opens it. She does not carry it into the meeting; she waits
until the hall has emptied at 20:30 and gives it to Mariam in the yard, and Mariam reads it
there. Nobody intervenes for any of it.

Late is the whole of it. By 20:30 the meeting has already happened: Mariam asked the room
where her brother's letter was, the loss stopped being private, and the room blamed Yusra for
it. The letter arriving does not undo that. Abdo has by then remembered moving the tray and
said so, so this is not a quiet repair; it is the truth arriving in the wrong order, after the
cost has been paid. Whether Yusra confesses is a second axis the player does not control, and
she does not confess in the plain day: by the time Mariam knows what the letter says, the two
of them are no longer in the same room.

Reachable three ways: move the letter from the cupboard to Mariam's yard before 09:41; put
Yusra and Abdo in the store room together before eleven; or make the tray label legible so
Abdo remembers in time. Each produces a different sub-state, and the same family. Moving the
ladder out of the yard is not one of them: Sami comes to the yard for the ladder, and nothing
in the day reads whether it is still there, so the errand happens and the take with it. The
ladder is prose in the schedule, not an object.

### B. The hall sorts itself out in public

Signature: three or more residents know who took it.

The letter surfaces in the room rather than in a corridor. Mariam may still get it, but
she gets it in front of everyone, which costs her exactly the thing her second goal was
protecting. The argument stops being about a letter and becomes about competence and
money: Nabil's back room, Abdo's eyes, Yusra's register.

It happens when the room hears it. Half an hour into the meeting, Rasha says out loud what
she saw from her window, and Nabil and Abdo believe her. That is a coin weighted at 400 per
mille rather than a switch, so the plain day lands here about two seeds in five and in
fam_late_arrival in the other three. It needs the loss to be public already, and it needs both
of the men she tells to be in the hall: a player who moves either of them out, or who gets
Mariam her letter before seven so that she has nothing to ask the room, makes this family
unreachable in that run.

### C. Nothing happens

Signature: nobody reads it, and Mariam stops asking.

The letter stays behind the crates. The meeting approves the roof. Mariam says nothing,
goes up, and sews until two in the morning. A plain run reaches this whenever a link in the
chain drops before Rasha looks: the shop talk does not happen, Nabil does not ask, or she
loses her nerve in the back room. Nobody intervenes in any of those either, which is the
point. If a family is only reachable by one particular move, it is an ending and not a
family, and the day the player leaves alone has to be able to go more than one way.

## Why these are families and not endings

No family is reachable by one sequence. A is the plain day as well as three ways in; B by at
least three. Within each family the sub-state varies: Yusra confesses or does not, the roof
is approved or deferred, Nabil admits the credit book or does not. Two runs in the same
family can end with different relationship axes and a different meeting outcome.

The test in the contract list is the check on that: at least three families reachable,
and none reachable only by one specific intervention sequence. If a family collapses to
a single path during tuning, it has become an ending and should be re-authored.
