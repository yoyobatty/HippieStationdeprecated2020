// Bot AI crew (hippiestation/code/modules/bots_ai). Kept here rather than in bot_goals.dm so every bot file sees
// them regardless of include order - Dream Maker re-sorts the .dme alphabetically, which put bot_breach.dm first.

// bot_log() and bot_log_verbose() are macros so that a line is only put together when something will keep it: a test run's
// transcript, game.log and bot_trace.log.zst (every round since 2026-11-10 but a bot-quiet one), admin chat with bot AI logging
// turned on. As procs their 940-odd callers built every line first, half a million a shift, even where nothing kept it. So nothing
// in a log line may do anything but read. While an admin has the Bot Crew panel open, each bot keeps its last few lines for it
// (hippiestation/code/modules/admin/bot_crew_panel.dm).
#define bot_log(B, msg) if(GLOB.bot_ai_log || GLOB.bot_ai_debug || GLOB.bot_crew_panel_open || B?.gym_run) bot_log_line(B, msg)
#define bot_log_verbose(B, msg) if(GLOB.bot_ai_verbose || B?.gym_run) bot_log_verbose_line(B, msg)

/// The most things one look round takes in (glance_at_items(), bot_knowledge.dm; find_item_goal(), bot_items.dm). Nobody takes in a
/// thousand at once, and a pile of hundreds on a tile in sight (somebody spawning a crate's worth for a test) cost each bot that looked
/// ~2 us a thing, a second at a time. Nearer things come first in what view() gives.
#define BOT_GLANCE_ITEMS_MAX 300

// What a /datum/bot_step's execute() returns
#define GOAL_STEP_PENDING 0
#define GOAL_STEP_SUCCESS 1
#define GOAL_STEP_FAIL -1

// Give up on the same goal at the same target this many times running, and the bot leaves that alone for a while (note_give_up(), bot_goals.dm)
#define BOT_GIVE_UP_LIMIT 4
#define BOT_GIVE_UP_REST (5 MINUTES)

// Where in handle_wander() a /datum/bot_duty is asked for (bot_duties.dm). Also the index of its list in bot_brain.duties.
#define BOT_DUTY_URGENT 1
#define BOT_DUTY_WORK 2
#define BOT_DUTY_LEISURE 3

// What a bot's after this part of its shift (bot_pursuits.dm)
#define BOT_PURSUIT_JOB "job"
#define BOT_PURSUIT_POWER "power"
#define BOT_PURSUIT_UPKEEP "upkeep"
#define BOT_PURSUIT_EXPLORE "explore"
#define BOT_PURSUIT_SOCIAL "social"
#define BOT_PURSUIT_CAREFUL "careful"

// Pastimes a bot can have (bot_personality.dm)
#define BOT_HABIT_SMOKER "smoker"
#define BOT_HABIT_GAMER "gamer"
#define BOT_HABIT_ANIMAL_LOVER "animal lover"
#define BOT_HABIT_BARFLY "barfly"
#define BOT_HABIT_MUSICIAN "musician"
#define BOT_HABIT_GAMBLER "gambler"
#define BOT_HABIT_FIT "keeps fit"

// How long the accelerator is held back for a coil or rod nobody can get to (goals/setup_tesla_engine.dm)
#define BOT_CAGE_PATIENCE (5 MINUTES)

// How bad a crime is (goals/security_patrol.dm). Murder and the capital crimes go to whoever's in charge (bot_law.dm).
#define BOT_CRIME_MINOR 1
#define BOT_CRIME_MAJOR 2
#define BOT_CRIME_MURDER 3

// Somebody with a tank bomb in their hands (bot_fighting.dm): how close nobody comes, and how far the crew run from them
#define BOT_BOMB_KEEP_AWAY 5
#define BOT_BOMB_RUN_FROM 10

// What whoever's in charge rules for a capital charge (bot_law.dm)
#define BOT_VERDICT_PERMABRIG "permabrig"
#define BOT_VERDICT_INJECTION "lethal injection"

// How a bot plays the round (bot_personality.dm)
#define BOT_STYLE_NORMAL "normal"
#define BOT_STYLE_POWERGAMER "powergamer"
#define BOT_STYLE_HUNTER "antag hunter"
#define BOT_STYLE_PARANOID "paranoid"
#define BOT_STYLE_HOPPER "role-hopper"
#define BOT_STYLE_ROBUST "robust"

/// How a traitor goes about it (goals/robust.dm).
#define BOT_TRAITOR_UNDERCOVER "undercover" //an emag and its objectives, and nobody the wiser until it's caught
#define BOT_TRAITOR_HIT_LIST "hit list" //an emag and a pistol (no suit, since 2026-11-10), its targets, the Captain and Security, and whoever gets in the way
#define BOT_TRAITOR_RAMPAGE "rampage" //the suit, and everybody
/// The chance a rampaging traitor suits up with another traitor already in one, divided by how many are (goals/traitor.dm wants_nanosuit())
#define BOT_EXTRA_SUIT_CHANCE 35
#define BOT_TRAITOR_CORNERED "cornered" //caught: fights whoever comes for it and still goes for its own target, and nobody else
#define BOT_TRAITOR_SABOTEUR "saboteur" //undercover, with sabotage on top of its objectives (goals/sabotage.dm). Only ever asked for: the plan stays undercover

/// What path_engine_astar() (bot_path_engine.dm) returns when AStar() should do the search itself
#define PATH_ENGINE_FALLBACK -1

/// The skill dial (bots_ai/foundation/skill.dm): from here up a bot knows the tricks a robust player does
#define BOT_SKILL_MID 0.6
/// and from here up it's apex: every trick, set up on purpose
#define BOT_SKILL_APEX 0.9
/// What a way through a locker, canister or tank costs on top of the step, in tiles (foundation/movables.dm)
#define BOT_MOVABLE_PATH_PENALTY 10
/// A fuel tank's blast, explosion(0, 1, 5, flame_range = 5): the light blast and the flames reach five tiles, six out is clear (foundation/tactics.dm)
#define BOT_TANK_CLEAR 6
/// What a blob's strain means for the crew, once somebody's put an analyzer on it (goals/blob_tactics.dm bot_strain_tactic())
/// Burn makes it spread or throw flames: no welders, no lasers
#define BLOB_TACTIC_NO_BURN (1<<0)
/// A blow makes it lash out at everybody beside it: no clubs, no bullets
#define BLOB_TACTIC_NO_BRUTE (1<<1)
/// Water hurts it: extinguishers
#define BLOB_TACTIC_SPRAY (1<<2)
/// Shrugs off explosions: no bomb on it
#define BLOB_TACTIC_NO_BOMB (1<<3)

// bm5 social
/// Between one answer and the next from a bot to somebody talking to it: about as long as it takes to read what they said and start typing (bot_chatter.dm, bot_conversation.dm)
#define BOT_ANSWER_GAP (2.5 SECONDS)
/// How long a bot that has just reacted to something it overheard (not said to it) waits before reacting to another, 8 to 20 seconds (bot_chatter.dm, bot_conversation.dm)
#define BOT_REACTION_GAP_MIN (8 SECONDS)
#define BOT_REACTION_GAP_MAX (20 SECONDS)
// bm5 antags
/// How long a wizard or an operative leaves somebody it couldn't get to alone before it picks them again (robust_rested, goals/wizard.dm,
/// goals/nuke_ops.dm): the nearest man in view behind a door it won't force was picked again the moment the goal was dropped
#define BOT_ANTAG_TARGET_REST (30 SECONDS)
// bm5 security
/// How long a walk with a prisoner that came to nothing is remembered (goals/security_custody.dm note_escort_failed()), the longest wait
/// before the next go (it doubles from 15 s), the failures before the baton goes in first, and the failures before another officer is asked
/// to take them in. Used by goals/security_patrol.dm and security_custody.dm.
#define BOT_ESCORT_MEMORY (10 MINUTES)
#define BOT_ESCORT_REST_MAX (2 MINUTES)
#define BOT_ESCORT_STUN_AFTER 2
#define BOT_ESCORT_HAND_OVER_AFTER 4
// bm5 movement
/// What a route search is made to pay, in extra tiles of walking, for each thing it would have to break or climb to go that way
/// (bot_turf_penalty(), bot_pathing_permissive.dm, and the same table in the path engine, bot_path_engine.dm): so the cheapest way through is the one it takes.
#define BOT_PENALTY_WINDOW 60
#define BOT_PENALTY_GRILLE 10
#define BOT_PENALTY_WINDOOR 20
#define BOT_PENALTY_TABLE 8
/// And for a shut airlock: one with security shielding to strip, or any other, and on top of either a welded seam to cut (about four seconds).
#define BOT_PENALTY_AIRLOCK_SHIELDED 25
#define BOT_PENALTY_AIRLOCK 8
#define BOT_PENALTY_WELDED 15
// bm5 medical
/// The longest a chemist waits its turn at a chem machine (the heater, the pressure chamber, the ChemMaster) somebody else is working, before it
/// takes their beaker out and sets it down on the side (goals/chem_lab.dm, goals/synthesize_medicine.dm).
#define BOT_CHEM_QUEUE_WAIT (90 SECONDS)
// The ground planner (foundation/atlas_ground.dm): what a tile is to somebody crossing it on foot with a pick
#define GROUND_OPEN 1
#define GROUND_ROCK 2
#define GROUND_BLOCKED 3

/// How far from the flames it gets before it stops, drops and rolls. The roll takes six or seven seconds, and a plasma fire spreads a tile
/// a second or so: two tiles off, the fire caught it up on the floor every time (gym, plasma fire).
#define BOT_ROLL_CLEAR_OF_FLAMES 4
/// And from air that would burn: a plasma cloud that catches goes up all at once, eight tiles in a second (gym, plasma fire).
#define BOT_ROLL_CLEAR_OF_FUEL 2
/// How near the flames have to be for that air to count (bot_too_near_fire()).
#define BOT_FUEL_NEAR_FLAMES 10
