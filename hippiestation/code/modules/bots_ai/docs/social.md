# Bots talking and dealing with each other

The social side of the bot crew: what they say, to whom, how they answer a person, how they ask each other for help and favours, who they
like, what they do when they see trouble, and the trouble they make themselves (greytide, pranks, quarrels). Reviewed 2026-12-01 (branch
`bm5/social`) against batch `bm5_ev1`: twelve 40-minute Bot Shifts, 30 bots, chaos 1.

Read this first if a bot says something odd, repeats itself, won't answer, or stands holding a door.

## What it does in play

- **Speech.** A bot types a line the way a person does: a moment to notice it has something to say, then typing time by length, then it goes
  out. Each bot types its own way for the round (proper, casual lower case, or sloppy with "u" and "idk"). A line it said lately, or that
  somebody nearby just said, is kept back (`worth_saying()`).
- **Being spoken to.** Face to face, by name, or on the radio to its name or job, it answers what was asked: what it's doing, where
  somebody is, who the Captain is, is the shuttle called, can it fetch a wrench, take me to Cargo, wait here, call Security. What it can't
  answer it says so, or asks what they meant.
- **Talking to each other.** Two bots with a minute to spare make small talk, or a short conversation (a joke, a grumble, shop talk,
  gossip, "bar after this?"). A person can put a word in.
- **Promises.** A meeting, a favour, something lent or borrowed and an order of food are each held on to (`bot_promises.dm`): with whom,
  where, by when, and what came of it. A bot finishes what it's on first, goes, waits about two minutes, asks on the radio where they
  are, waits longer if it's told why, and gives up if they never show. Whoever never came is refused next time until they say sorry. A
  player can ask along ("Sam, fancy a drink in the bar?"), move it ("make it the library instead"), join in ("mind if I join you?") or
  call it off ("can't make it, sorry").
- **Lending.** Somebody short of a tool asks the radio, somebody who can spare one lends it, and it goes back (`bot_loans.dm`). A careless
  borrower has to be asked. One that keeps it isn't lent anything again. An offer made to a bot that's busy is held for three minutes.
- **Food orders.** The cook brings a dish over to whoever radioed for it. If there's no way in to them it goes back on the kitchen counter,
  the cook says so on the radio, and it's kept for them for six minutes. Whoever ordered it asks after it if it's late.
- **Accusations.** "Max is a traitor!" sends one officer to ask Max for a look in the bag (`bot_accusations.dm`). Whoever saw something
  speaks up, a friend stood by Max warns them, and Max might hide the emag in a locker first. The officer counts people who'd know, not
  how often it's been said. A clean bag costs the accuser their word the next time. Two people who saw the killing is enough for the brig
  without anything in the bag. An officer who's told by a crewmate goes and asks as well.
- **Calls and favours.** "Medic to the bar", "janitor, spill in the hallway", "can somebody let me out": whoever's trade it is takes it and
  comes. Bots call for each other the same way.
- **Departments helping each other.** Anybody short of something that comes in a crate asks Cargo, Cargo orders it and sends it by MULE
  or by hand, and somebody from the department collects it. Chemistry and Botany trade poppies; Robotics prints limbs and Science a
  defibrillator for Medbay; staff ask Security for backup.
- **Seeing trouble.** Bystanders call a fight, a smashing spree, or somebody in a staff-only room in on the radio, step in if they have the
  nerve, run if they haven't. A bomb going live clears the room.
- **Making trouble.** Assistants (and the odd clown) roll as greytiders: arm up with a toolbox, smash a department, shove somebody, call a
  riot. A chaos director starts a quarrel, brawl, pickpocket or riot every 3 to 7 minutes. The Clown throws pies, draws on the floor, leaves
  a banana skin and hides in lockers.
- **Engineers and tripped lights.** An engineer who knows a room's lighting has been switched off (the shift notes say which department)
  walks to each of its APCs and sets Lighting back to Auto, asking the AI to open doors its ID won't: on the radio and with the door's
  request, at the department's door and then the room's own if that's shut to it too (Cargo's, then the Quartermaster's Office). A door
  opened for it is its way in for that walk (`let_in_door`, `bot_doors.dm`).

## Files

| File | What it holds |
|---|---|
| `bot_chat.dm` | `bot_say()`, the front door every spoken line goes through; the stock line lists; the trace log |
| `bot_chatter.dm` | Answering what's said to it (`on_heard_speech()`, `answer_for()`), pacing and "worth saying", small talk, news, stepping aside when walked into |
| `bot_typing.dm` | How each bot types: shortcuts, lower case, slips fixed with `word*` |
| `bot_conversation.dm` | Moods, reactions to announcements, insults and arguments, "who's the Captain", status and roll-call answers |
| `bot_asks.dm` | Job titles called as names, "wait", what a prisoner is in for, the HoP's access requests, pleas when arrested, accusations |
| `bot_favours.dm` | Favours: show me the way, bring me, wait here, call Security, go away |
| `bot_promises.dm` | Promises: what was agreed with whom and what came of it; meetings from start to finish; a favour seen through |
| `bot_loans.dm` | Things lent and given back; food orders from the ordering side |
| `bot_accusations.dm` | An accusation looked into: the officer, the accused, the witnesses, and whose word counts after |
| `bot_banter.dm` | Jokes, flirting, arguing, favourites, who it likes |
| `bot_talk_more.dm` | Answers to what the user said that got nothing: truce, healing, "give me back my PDA", explosions heard, a hole in the hull |
| `bot_threads.dm` | Conversations between two bots (a script worked out at the start, said a line at a time) |
| `bot_social.dm` | Regard (friends and people it can't stand), first impressions, walking off with a friend |
| `bot_requests.dm` | Calls for help and how they're taken; being shut in and asking to be let out; holding a door open |
| `bot_radio.dm` | Whether a call got out over the radio; telling an officer in person when it didn't |
| `bot_collabs.dm` | Cargo orders and delivery by MULE or by hand, poppies, limbs and a defibrillator for Medbay, backup calls |
| `bot_witness.dm` | What bystanders do about a fight, vandalism, trespass, a bomb, an accident; gas and engine griefing by players |
| `bot_chaos.dm` | The chaos director and its incidents; the Bot Shift tallies |
| `bot_identity.dm` | The stand-in for a client's preferences when a bot spawns; fake keys; names |
| `goals/greytide.dm` | Greytiders: arming up, smashing, shoving, riots; the Clown's banana |
| `goals/clown_pranks.dm` | Cream pies, crayon art, the locker ambush |
| `goals/light_breakers.dm` | Resetting an APC whose lighting is off |

## How a bot comes to do this

**Something is said** (`Hear()` in `bot_brain.dm` gives each line to `on_heard_speech()`): the line is offered, in order, to a code word, a
plea, a boss's order, a call for help, an accusation, a call by job title, a favour, a question and so on until one takes it. A bot only
answers somebody talking to it (its name, its job, face to face, or the nearest one to a question put to the room). Bots don't answer each
other here: bot-to-bot talk is `make_small_talk()` and `bot_threads.dm`.

**It has nothing to do** (`handle_wander()` calls `handle_idle_chat()`): every one to three minutes (sooner for the chatty) it picks somebody
near to talk to, or mutters to itself.

**A call is made** (`heard_call()` or a bot's own `call_for()`): the line is read for a trade and a place; a request opens; the nearest bot
of that trade that is free takes it (`bot_offer_request()`), says so on the channel and walks there (`answer_call` goal). A call nobody was
free for is picked up later by the `answer_call` duty, which interrupts everyday work. A call that never got out over the radio is kept and
told to the next officer in person.

**It sees trouble** (`keep_an_eye_out()` every few seconds, and the hooks `bot_security_witness_combat()` and `log_bomber()`): a witness reacts after a
person's reaction time, calls it in once, and by nerve and friendship steps in, keeps out of it or runs.

**Greytide** (`greytide` duty, `plan_mischief()`): a bot rolled as a greytider, rested and past the first five minutes, arms up (`arm_up`), then
chains straight on to a spree, a shove or a pickpocket. **Pranks**: three Clown duties, pastimes only.

## The main goals

| Goal | Strategy and steps |
|---|---|
| `answer_call` | walk to the caller or the place named, then `attend_call` (the call's kind does the rest: treat, mop, engineering round, clone) |
| `hold_door` | after opening a door for somebody shut in: stand beside it, open it again when it shuts, until they're through, they stop getting nearer for 12 s, or 45 s are up |
| `tag_along` | follow somebody for 30 to 90 s at two tiles |
| `favour/guide`, `favour/stay`, `favour/deliver` | walk ahead and wait for them; stay put; set an item down at their feet |
| `deliver_crate`, `deliver_crate/by_mule` | grab a crate in the bay, pull it to a department's door, or load a free MULE and send it to that department's beacon |
| `unpack_crate` | open a delivered crate at the door and take out what the department asked for (not while a MULE stands on it) |
| `drop_off`, `print_limb` | print a cyborg limb at the exosuit fabricator; leave it on Medbay's counter and say so |
| `tide/arm_up`, `tide/smash`, `tide/harass`, `tide/pickpocket`, `tide/banana_skin` | fetch a toolbox or extinguisher; a 100 s spree at what is worth breaking; shoves; the strip menu; eat a banana and drop the skin |
| `clown_pie`, `crayon_art`, `locker_ambush` | fetch a pie, throw it from four tiles and run; draw on a hallway floor with the crayon's own window; hide in a locker for 90 s and jump out |
| `reset_light_breaker` | walk to the APC (or the door to ask the AI at), swipe ID, Lighting to Auto, swipe again |

## Knobs

Defines at the top of each file (all `#undef`ed at the bottom; the three shared ones are at the end of `code/__DEFINES/~hippie_defines/bots_ai.dm`):

- Speech: `BOT_SAID_REPEAT` (90 s, a bot's own line), `BOT_RADIO_REPEAT` (20 s, anybody's radio line), `BOT_ECHO_RANGE` (9 tiles, a line aloud),
  `BOT_HEARD_LINES_PER_SECOND` (10), `BOT_IDLE_CHAT_MIN/MAX` (1 to 3 min), `BOT_ANSWER_GAP`, `BOT_REACTION_GAP_MIN/MAX` (shared),
  `BOT_BUMP_SAY_GAP` (3 min) and `BOT_BUMP_SAY_ODDS` (15%) for a "sorry" at being walked into, `BOT_ARGUMENT_GAP` (6 min).
- Calls: `BOT_REQUEST_LIFETIME` (3 min), `BOT_REQUEST_REPEAT` (30 s), `BOT_HOLD_PATIENCE` (12 s).
- Favours and asks: `BOT_FAVOUR_LATER`, `BOT_FAVOUR_STAY`, `BOT_GUIDE_SLACK`, `BOT_TALKING_WITH`, `BOT_WAIT_FOR`, `BOT_ASK_STRICT/EASYGOING`.
- Collabs: `BOT_CARGO_ASK_GAP` (10 min), `BOT_BACKUP_GAP` (2 min).
- Witnesses: `BOT_DOGPILE_LIMIT` (3 on one person), `BOT_WATCH_INTERVAL`, `BOT_TRESPASS_PATIENCE`, `BOT_VANDAL_MAJOR_HITS`, the gas limits.
- Chaos and tiders: `BOT_CHAOS_GAP_MIN/MAX`, `BOT_CHAOS_SETTLE_IN`, `BOT_TIDE_SETTLE_IN` (5 min), `BOT_TIDE_REST` (4 min), `BOT_TIDE_SPREE` (100 s).
- Pranks: `BOT_PRANK_GAP` (4 min), `BOT_PIE_RANGE`, `BOT_AMBUSH_WAIT`.
- Config and world params: `BOT_CHAOS 0|1|2` in `hippiestation_config.txt` (world param `bot-chaos=<n>`; headless runs default to 0);
  `bot-reflexes=off` (no reactions to what's seen: for a control run); `bot-gym-pacing=1` (gym bots type their lines as in a live round).
- Gym-only switches on the brain, for scenarios that test them: `speech_rules_in_gym`, `threads_in_gym`, `typing_in_gym`, `boom_talk_in_gym`,
  `gym_asks_out`, `radio_hello_odds`, `thread_topic_wanted`.

## Gym scenarios

Names start with `chat:`, `speech:`, `asks:`, `call:`, `favours`, `griefing:`, `chaos:`, `greytide:`, `repairs:`, `cargo:`, `hold door:` and
`social:` (the last are this review's, in `gym/scenarios_bm5_social.dm`):

- `social: walked into forty times, a bot steps aside every time and says sorry now and then, not every time`
- `social: a delivered crate with the MULE still stood on it is left, then unpacked once it's gone`
- `social: a tider that's just armed itself goes straight on to smashing, it isn't left holding a toolbox for the duty's next look`
- `social: holds a door open for somebody shut in who doesn't come, and lets it go after a few seconds`
- `social: a conversation whose first line is kept back as a repeat ends there, and isn't answered`
- `social: shut in behind a blast door with its button in the room, it presses the button instead of calling for somebody to come`
- `social: a medal to give and the medal box in a locker, it takes the box out of the locker and doesn't try to pick the locker up`
- `social: a raider shut in where it broke in hacks its way out, and doesn't radio for somebody to open up`

A Bot Gym arena isn't a station level, so a gym bot never asks to be let out by itself; a scenario about being shut in sets `gym_asks_out`, and
`maybe_ask_to_be_let_out()` then runs for real. Scenarios that count on a global list (the news, "somebody's dead", the shut-in calls) are one-run
tests: several runs at once share the server, and its arenas hear each other.

Run them: `NOCOMPILE=1 tools/bot_gym/run_bot_gym.sh "social:" 3`. Before and after a change: `tools/bot_gym/ab_gym.sh "social: walked" 3
hippiestation/code/modules/bots_ai/bot_chatter.dm`. The whole area: a filter of `"chat:|speech:|asks:|call:|favours|griefing:|chaos:|greytide:|repairs:|cargo:|social:|hold door"`.

To look at a batch: `python tools/bot_gym/speech_report.py <batch>` (volume, repeats, bursts; `--grep REGEX` shows lines in context),
`python tools/bot_gym/speech_compare.py` (the same against the logged player's rounds), `python tools/bot_gym/goal_stats.py <batch> --goal
"hold_door|tide/arm_up|print_limb" --hist --long 600` (how long goals last and how they end).

## What the review found (bm5_ev1) and what changed

- Four stock lines ("Sorry.", "Oh, sorry.", "Go ahead.", "My bad.") were 2,311 of 14,270 lines, 16% of everything said: fixed with a gap per
  bot and eight lines in turn.
- Chat volume is not too high: 0.99 lines per bot per game minute against 0.97 for bots in live rounds and 1.54 for the player; radio is 36%
  of lines against the player's 37%. Common is 79% of the radio because `;` is the default channel; 14% of Common is shut-in calls and the
  answers to them (see below).
- A crate set down under its MULE can't be opened; three crew gave up on it four times each. They leave it now.
- Only 23 of 98 tider arm-ups were followed by a spree within 90 s (the toolbox was put away by `tidy_hands()` in between). It chains on now.
- 46% of door holds stood the full 45 s with nobody coming. They let go after 12 s of no progress.
- A line `bot_say()` kept back was still logged as said, answered by the other bot, and carried a conversation on. Not any more.
- A bot shut in behind a blast door with its button in the room radioed for somebody to come and then walked to the button. It presses the button
  first now, and only calls if there's none (or it has pressed it four times to no effect).
- A bot that broke in (a raid or a spree, `tide/` goals marked `is_break_in`) and is shut in within 10 minutes (`broke_in_until`) sets off through the door
  on a goal of its own (`tide/break_out`, not lawful, so it hacks or forces the door) and doesn't radio to be let out: 133 of the 473 calls came from
  bots that had just begun a raid. With no way through it stays quiet and tries again in 2 minutes.
- `find_lawful_item()` returned the locker an item was in, and give_medal and the virus work tried to pick the locker up: two BOT AI EXCEPTIONs in
  12 shifts. It returns the item, with the locker as its loc.
- `bot_news()` threw the second news item with the same words away before anybody learned it: a second bomb on the test range was never known to
  those by it.
- `smash_spree` judged itself by the whole round's count of things smashed, so after the first spree every spree was a "success" even if it broke nothing.

## Known limits and open items

- **Shut-in volume (not this area's files).** 473 "let me out" calls in 12 shifts, mostly from Engineering's Engine Room, the Brig and the
  Bridge: bots shut in by department lockdown (`bot_departments.dm`: the Bridge, Council Chamber and Bridge Access blast doors are shut in the first
  minutes of the round with command staff inside, 81 closes in 12 shifts), and thieves caught raiding Engineering for gloves and then let out by
  engineers. The button case is fixed here (above); the lockdowns that put them in there are not.
- **Toolbox rule.** `leaves_behind()` (`bot_human.dm`) drops any toolbox the job doesn't use, whoever fetched it. Chained arm-ups work around it;
  a tider that gets delayed between arming and the spree still loses the toolbox.
- **Strong refs.** `cargo_blocked` (`goals/cargo.dm`) keys atoms (crates, MULEs) in a long-lived list on each brain, with no clean-up.
- **Limb printing.** Every roboticist prints its own three limbs for Medbay (62 prints in 12 shifts, 35 gave up for want of fabricator
  resources); a shared count would halve them. Left as the user's collab ruling has it.
- **Stock lines from the pursuits.** What a bot says about what it's up to ("Bar, anyone?", "This place is a mess.", "Not going anywhere
  alone, not after that.", `bot_pursuits.dm`) was 189 of Common's 4,130 lines (4.6%): 35% of them go out on the radio, the rest are said aloud.
