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

Four outcome families are signatures over those predicates. The most specific matching
signature wins; any others that also match are reported as secondary, so the summary can
say that this was mostly one story with a trace of another.

### A. The letter arrives late

Signature: Mariam has it, and no more than one person knows who took it.

The chain of displacements stays private. Mariam reads the letter; the roof gets fixed;
Nabil keeps his back room; Abdo never learns he moved anything. The cost is carried by
Yusra alone, and whether she confesses is a second axis the player does not control.

Reachable at least four ways: move the ladder out of the yard so the take never happens;
move the letter from the cupboard to Mariam's yard before 09:41; put Yusra and Abdo in
the store room together before eleven; or make the tray label legible so Abdo remembers
in time. Each produces a different sub-state, and the same family.

### B. The hall sorts itself out in public

Signature: three or more residents know who took it.

The letter surfaces in the room rather than in a corridor. Mariam may still get it, but
she gets it in front of everyone, which costs her exactly the thing her second goal was
protecting. The argument stops being about a letter and becomes about competence and
money: Nabil's back room, Abdo's eyes, Yusra's register.

Reachable by leaving the letter where the meeting will find it, by putting Rasha and
Nabil in the same room before seven, or by letting the confrontation run and then
planting the sublease where the room can see it.

### C. Someone else reads it

Signature: Mariam never gets it, and somebody reads it.

Rasha finds the envelope in the back room and opens it. Mariam spends the evening without an
answer, and the episode resolves a different relationship: Rasha and the woman across the
yard.

Sami and Yusra were named here as readers too, and the file does not carry them. No
intervention puts an object into a resident's hands, so a reader rule for Yusra would be a
rule nothing could ever fire. Sami's only route to holding the letter is his own take, so a
rule gated on his holding it would fire in every run and turn an outcome the player chooses
into something that always happens. A named reader with no rule is the same lie as a flag
with no producer, so the writeup names what the data has.

In a plain run it is Rasha who opens it, and that is what the gate on her rule is for: the
guard reads the belief her window gave her, the one the witness rule grants and nothing else
does, so the chain that starts at 09:41 is what sends her down to the back room at 16:20. No
player is needed for that. Break the chain before it carries, and she has no reason to go.

This is the family that proves the episode is not four endings. The letter is not a
prize to be collected; it is a document that changes whoever holds it, and the player
can choose whose hands those are.

### D. Nothing happens

Signature: nobody reads it, and Mariam stops asking.

The letter stays behind the crates. The meeting approves the roof. Mariam says nothing,
goes up, and sews until two in the morning. A plain run reaches this whenever a link in the
chain drops before Rasha looks: the shop talk does not happen, Nabil does not ask, or she
loses her nerve in the back room. Nobody intervenes in any of those either, which is the
point. If a family is only reachable by one particular move, it is an ending and not a
family, and the day the player leaves alone has to be able to go more than one way.

## Why these are families and not endings

No family is reachable by one sequence. A is reachable four ways; B by at least three;
C by the plain day, when the chain carries and Rasha goes down to the back room. Within each family the sub-state varies: Yusra confesses or does not, the roof
is approved or deferred, Nabil admits the credit book or does not. Two runs in the same
family can end with different relationship axes and a different meeting outcome.

The test in the contract list is the check on that: at least three families reachable,
and none reachable only by one specific intervention sequence. If a family collapses to
a single path during tuning, it has become an ending and should be re-authored.
