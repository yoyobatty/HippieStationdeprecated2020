# Differences with /tg/

The best practice to have while coding is to keep everything modularized, or the most possible. Sometimes, through,
 it's not possible and you're required to edit some files inside the code folder, which is /tg/'s code. This file is intended to have a list of the files changed.

# Sorted alphabetically filepath-wise.

## code/__DEFINES/atmospherics.dm (CALCULATE_ADJACENT_TURFS() queues on SSair.adjacent_rebuild)
## code/__DEFINES/diseases.dm
## code/__DEFINES/layers.dm (planes for the emissive bloom, thermal goggles, T-ray glow and a trip's vision; the planes above each moved up)
## code/__DEFINES/MC.dm
## code/__DEFINES/misc.dm
## code/__DEFINES/mobs.dm
## code/__DEFINES/role_preferences.dm
## code/__DEFINES/rust_g.dm (rust-g 7.0.0's file as released; was a cut-down copy. The SQL defines moved out of ~hippie_defines/sql.dm into it)
## code/__DEFINES/tgs.dm (TGS DMAPI 7.4.0, the upstream file as released; was 5.2.7)
## code/__HELPERS/\_logging.dm (shutdown_logging() closes hippie_log and quickwrite too, the modular copy never ran)
## code/__HELPERS/AStar.dm (astar_tally; get_path_to() takes a search slot in turn, astar_take_slot(), and lets it go only while it still has it, astar_let_go())
## code/__HELPERS/game.dm (get_hearers_in_view(): radios found once, a hearer added once, each tile and range remembered for the tick; get_mobs_in_radio_ranges() doesn't ask a radio with nobody but radios in reach; a remembered list skips mobs deleted since; the memo is a global let go of by a timer once its tick is over, clear_hearers_memo())
## code/__HELPERS/icon_smoothing.dm (SMOOTH_GROUP_POOL_WATER, MAX_S_TURF 41: pool water edges, pool_water_look.dm)
## code/__HELPERS/icons.dm
## code/__HELPERS/mobs.dm (do_after(), do_mob(), do_after_mob() refuse a deleted mob)
## code/__HELPERS/time.dm (update_midnight_rollover(): only a jump back of half a day counts as midnight, not a clock set back a second)
## code/__HELPERS/priority_announce.dm (minor_announce(): the bot crew hears it, oldbase sounds)
## code/__HELPERS/radiation.dm
## code/__HELPERS/roundend.dm
## code/__HELPERS/text.dm
## code/__HELPERS/unsorted.dm
## code/_onclick/adjacent.dm (ClickCross() copies a pile's contents first, LOOP_CONTENTS)
## code/_onclick/hud/parallax.dm (out of the .dme: rewritten whole as hippiestation/code/_onclick/hud/parallax.dm, the sky's layers come from the round's theme and slide with the eye's glide)
## code/\_onclick/item_attack.dm (an object hit by an item is told which side it was hit from, Paradise #33082)
## code/controllers/configuration/entries/dbconfig.dm
## code/controllers/configuration/entries/general.dm (default client view is 19x15, with 15x15 for the square preference)
## code/controllers/failsafe.dm
## code/controllers/master.dm (starts the lobby build once startup is done, and lets it set its own tick limit while it runs: build_ticklimit, lobby_build.dm; RunQueue() hands ignite() the run's fire_generation, and counts the fire()s it gives up on (stale_fires); holds a subsystem to its tick_share of each tick, hippiestation/code/controllers/tick_share.dm)
## code/controllers/subsystem.dm (ignite() takes the run's generation; pause() from a fire() the MC gave up on leaves the new run's state alone, current_run())
## code/controllers/subsystem/adjacent_air.dm (out of the .dme: its queue is SSair's first stage now, as on tg later)
## code/controllers/subsystem/air.dm (adjacent_rebuild: turfs' neighbours worked out at the start of each fire, was SSadjacent_air once a second; setup_template_machinery() runs atmosinit() before the pipelines; fire() starts with tile_engine_fire_start(): a world that grew restarts the engine, and a paused follow-up carries on)
## code/controllers/subsystem/assets.dm
## code/controllers/subsystem/atoms.dm (startup skips the levels the lobby build makes; objects with an explosion_block are counted on their turf after Initialize, explosions_block.dm)
## code/controllers/subsystem/blackbox.dm
## code/controllers/subsystem/dbcore.dm (out of the .dme: rewritten whole as hippiestation/code/controllers/subsystem/dbcore.dm, rust_g instead of BSQL)
## code/controllers/subsystem/discord.dm
## code/controllers/subsystem/explosions.dm (shaped explosions through hippiestation/code/controllers/subsystem/explosions_shape.dm; Check Bomb Impact; spread over ticks; blame; realistic blasts through hippiestation/code/modules/explosion_realism/: air, sealed rooms, glass past the damage, sounds, fragments; the shape cache key counts hits, so a chained blast in the same tick sees the walls already broken)
## code/controllers/subsystem/garbage.dm (at startup Queue() keeps refs as two numbers, not kept-alive ref strings; SSdemo marks only while it records, DEMO_ON; and all round now: kept ref strings with rising ids made BYOND rebuild its string table every ~982 qdels, 120 ms each)
## code/controllers/subsystem/icon_smooth.dm (Initialize() clears SMOOTH_QUEUED on atoms it skips for having no z)
## code/controllers/subsystem/input.dm
## code/controllers/subsystem/job.dm
## code/controllers/subsystem/mapping.dm (Lavaland and the space ruin levels held for the lobby build; ruins moved to seed_startup_ruins())
## code/controllers/subsystem/machines.dm (fire() walks its run by index and cuts it once; idle machines go to sleep and their power is charged through their area, hippiestation/code/game/machinery/machine_sleep.dm)
## code/controllers/subsystem/mobs.dm
## code/controllers/subsystem/npcpool.dm (fire() skips and drops a null or deleted creature in its run, as SSidlenpcpool's already did nulls)
## code/controllers/subsystem/stickyban.dm
## code/controllers/subsystem/throwing.dm (finalize() calls end_flight(): glide, look and landing, hippiestation/code/modules/throwing/throw_flight.dm)
## code/controllers/subsystem/ticker.dm (the round waits for the lobby build)
## code/controllers/subsystem/timer.dm (a timer writes only the vars it sets: id defaults to TIMER_ID_NULL, hash and hash_owner only when unique)
## code/controllers/subsystem/vote.dm
## code/datums/brain_damage/imaginary_friend.dm (the friend's picture is set up async and is never an AI's or a cyborg's)
## code/datums/components/chasm.dm (is_safe() by locate(), no copy of the tile's contents)
## code/datums/components/crafting/crafting.dm (a result CheckParts() swapped for another item hands over that item, not the deleted one: explosive lance, Pin Removal)
## code/datums/components/material_container.dm
## code/datums/components/squeak.dm (a pile of squeaky things squeaks once for each thing that comes onto it; the pile's remembered movers are kept by REF(), so a crossed squeaky toy holds nothing that gets deleted)
## code/datums/datumvars.dm
## code/datums/diseases/\_MobProcs.dm
## code/datums/diseases/advance/symptoms/heal.dm (plasma fixation reads the visible amount of plasma from GAS_META)
## code/datums/elements/atmos_sensitive.dm
## code/datums/helper_datums/getrev.dm
## code/datums/hud.dm
## code/datums/mutations/actions.dm
## code/datums/mutations/body.dm
## code/datums/progressbar.dm
## code/datums/status_effects/neutral.dm
## code/datums/status_effects/status_effect.dm
## code/datums/tgs_event_handler.dm
## code/datums/wires/airlock.dm
## code/datums/world_topic.dm
## code/game/atoms.dm (an atom made on a level the lobby build is making waits for it; Destroy() survives an alternate appearance taking others with it; SSdemo.mark_new() only while it records, DEMO_ON)
## code/game/atoms_movable.dm (doMove() skips no_cross_checks like Move(); throw_at() keeps gentle and starts the flight, safe_throw_at() passes gentle on, hippiestation/code/modules/throwing/)
## code/game/gamemodes/changeling/changeling.dm !Should be modularized. Can be done easily.
## code/game/gamemodes/game_mode.dm
## code/game/gamemodes/traitor/traitor.dm !Should be modularized. Can be done easily.
## code/game/machinery/\_machinery.dm (the malfunction warning tells the bots who can see it, bot_notice_sizzle() in bots_ai/bot_hazards.dm)
## code/game/machinery/buttons.dm
## code/game/machinery/camera/camera.dm
## code/game/machinery/computer/arcade.dm (user, not usr: null when a bot does it)
## code/game/machinery/computer/atmos_control.dm (out of the .dme: rewritten whole as hippiestation/code/game/machinery/computer/atmos_control.dm, tg's later tank sensors and consoles: the sensor holds its tank's injector and vent, linked by multitool or by sharing a sealed tank, and the consoles drive them directly instead of by radio)
## code/game/machinery/computer/card.dm (buttons pressed with nothing there: guards, testkit fuzz_ui)
## code/game/machinery/computer/cloning.dm
## code/game/machinery/computer/communications.dm (the alert swipe reads a worn ID; a change locks the level for a minute, communications_tgui.dm)
## code/game/machinery/computer/gulag_teleporter.dm (buttons pressed with nothing there: guards, testkit fuzz_ui)
## code/game/machinery/computer/launchpad_control.dm (buttons pressed with nothing there: guards, testkit fuzz_ui)
## code/game/machinery/computer/security.dm
## code/game/machinery/dance_machine.dm (buttons pressed with nothing there: guards, testkit fuzz_ui)
## code/game/machinery/doors/airlock.dm
## code/game/machinery/doors/airlock_types.dm !Should be modularized. Can be done easily.
## code/game/machinery/doors/brigdoors.dm (trapdoors; a cell door open for an ID when the sentence ends stays open)
## code/game/machinery/flasher.dm
## code/game/machinery/launch_pad.dm (buttons pressed with nothing there: guards, testkit fuzz_ui)
## code/game/machinery/navbeacon.dm (buttons pressed with nothing there: guards, testkit fuzz_ui)
## code/game/machinery/pipe/construction.dm (runtime or qdel loop on a bare or deleted thing: guards, testkit sweep)
## code/game/machinery/pipe/pipe_dispenser.dm (user, not usr: null when a bot does it)
## code/game/machinery/porta_turret/portable_turret.dm (user, not usr: null when a bot does it)
## code/game/machinery/porta_turret/portable_turret_cover.dm (runtime or qdel loop on a bare or deleted thing: guards, testkit sweep)
## code/game/machinery/spaceheater.dm (user, not usr: null when a bot does it)
## code/game/machinery/syndicatebomb.dm (timer prompt default is a number)
## code/game/machinery/telecomms/broadcasting.dm
## code/game/machinery/telecomms/telecomunications.dm
## code/game/mecha/equipment/tools/mining_tools.dm
## code/game/mecha/mech_fabricator.dm (buttons pressed with nothing there: guards, testkit fuzz_ui)
## code/game/mecha/mecha_defense.dm (facing armour goes by the mech's facing; it took dir2angle(src), null, so every hit from the north was a backstab)
## code/game/mecha/working/ripley.dm (only the pilot unloads the cargo; the unload link worked for anyone, Paradise e0f0ec151b8)
## code/game/objects/effects/decals/cleanable.dm (a decal that never merges skips the walk of the tile's decals)
## code/game/objects/effects/effect_system/effects_other.dm
## code/game/objects/effects/effect_system/effects_smoke.dm
## code/game/objects/effects/portals.dm (tile engine neighbour cache, tile_engine.dm)
## code/game/objects/effects/spiders.dm (spiderlings step every half decisecond, not every tick, with the glide to match)
## code/game/objects/empulse.dm !Should be modularized. Can be done easily.
## code/game/objects/items.dm
## code/game/objects/items/AI_modules.dm (user, not usr: null when a bot does it)
## code/game/objects/items/cards_ids.dm (user, not usr: null when a bot does it)
## code/game/objects/items/circuitboards/machine_circuitboards.dm (user, not usr: null when a bot does it)
## code/game/objects/items/crayons.dm
## code/game/objects/items/defib.dm
## code/game/objects/items/devices/aicard.dm (buttons pressed with nothing there: guards, testkit fuzz_ui)
## code/game/objects/items/devices/flashlight.dm !Should be modularized. Can be done easily.
## code/game/objects/items/devices/forcefieldprojector.dm (a deleted projector takes its fields with it)
## code/game/objects/items/devices/laserpointer.dm (the upgraded pointer's ultra diode is inside it, and the plain one is gone)
## code/game/objects/items/devices/PDA/PDA.dm (EMP recovery on a timer, not spawn())
## code/game/objects/items/devices/pipe_painter.dm (user, not usr: null when a bot does it)
## code/game/objects/items/devices/radio/radio.dm (a jammer off the map is skipped; EMP recovery on a timer, not spawn())
## code/game/objects/items/devices/scanners.dm (health analyser reports blast lung, explosion_realism/blast_injuries.dm)
## code/game/objects/items/devices/traitordevices.dm (user, not usr: null when a bot does it; a deleted jammer leaves the jammer list)
## code/game/objects/items/extinguisher.dm (user, not usr: null when a bot does it)
## code/game/objects/items/grenades/plastic.dm (Destroy() returns its qdel hint)
## code/game/objects/items/handcuffs.dm (runtime or qdel loop on a bare or deleted thing: guards, testkit sweep)
## code/game/objects/items/hourglass.dm ("the the": BYOND adds the article itself, testkit sweep)
## code/game/objects/items/robot/robot_items.dm
## code/game/objects/items/robot/robot_upgrades.dm ("to to" in two descriptions, testkit sweep)
## code/game/objects/items/RPD.dm (user, not usr: null when a bot does it)
## code/game/objects/items/stacks/rods.dm
## code/game/objects/items/stacks/sheets/glass.dm
## code/game/objects/items/stacks/stack.dm
## code/game/objects/items/storage/book.dm (buttons pressed with nothing there: guards, testkit fuzz_ui)
## code/game/objects/items/storage/boxes.dm (user, not usr: null when a bot does it)
## code/game/objects/items/stunbaton.dm
## code/game/objects/items/tools/wirecutters.dm !Should be modularized. Can be done easily.
## code/game/objects/items/toys.dm (user, not usr: null when a bot does it)
## code/game/objects/items/twohanded.dm (spear/CheckParts(): the explosive lance is handed over, keeps the old spear's make, and the old spear and tip are deleted, not put in a deleted spear)
## code/game/objects/obj_defense.dm (bullets hit from the side their flight angle points back to; pushes say where they came from; junk thrown at a singularity doesn't damage what's in its way)
## code/game/objects/structures/barsigns.dm
## code/game/objects/structures/door_assembly.dm (user, not usr: null when a bot does it)
## code/game/objects/structures/electricchair.dm (runtime or qdel loop on a bare or deleted thing: guards, testkit sweep)
## code/game/objects/structures/ghost_role_spawners.dm (user, not usr: null when a bot does it)
## code/game/objects/structures/grille.dm
## code/game/objects/structures/headpike.dm (runtime or qdel loop on a bare or deleted thing: guards, testkit sweep)
## code/game/objects/structures/janicart.dm (user, not usr: null when a bot does it)
## code/game/objects/structures/ladders.dm (user, not usr: null when a bot does it)
## code/game/objects/structures/morgue.dm (runtime or qdel loop on a bare or deleted thing: guards, testkit sweep)
## code/game/objects/structures/windoor_assembly.dm (user, not usr: null when a bot does it)
## code/game/objects/structures/window.dm
## code/game/sound.dm (playsound_local() dulls everything while a blast has the ears ringing, explosion_realism/blast_senses.dm)
## code/game/turfs/change_turf.dm (a level the lobby build is making gets its lighting at the end; the explosion block counts carry over to the new turf, explosions_block.dm)
## code/game/turfs/closed/minerals.dm (user, not usr: null when a bot does it; an ore seam spreads from one list in its first turf instead of recursing through ChangeTurf(), which could pass BYOND's recursion limit and end the lobby build's atom init)
## code/game/turfs/closed/wall/reinf_walls.dm (singularity_pull stops if the wall pull already dismantled it)
## code/game/turfs/open.dm
## code/game/turfs/open/floor/plating/asteroid.dm (cave mob spawns look for mobs on each tile instead of urange(); a tendril checks the other tendrils, which the mob-only loop never saw)
## code/game/turfs/open/lava.dm (is_safe() by locate(), no copy of the tile's contents)
## code/game/turfs/open/space/space.dm (set_starlight() retints the camera pictures' starlight copies, map_view.dm; space put back at runtime tells the tile engine, tile_engine.dm)
## code/game/turfs/turf.dm (Enter() skips non-dense items; Exit() skips BYOND's built-in and asks only structures, doors and proximity fields)
## code/game/world.dm !Needs modularization! This stuff is crap.
## code/modules/admin/admin.dm
## code/modules/admin/admin_investigate.dm (investigate_log() writes through the log writer's thread)
## code/modules/admin/admin_ranks.dm
## code/modules/admin/admin_verbs.dm
## code/modules/admin/chat_commands.dm
## code/modules/admin/create_poll.dm
## code/modules/admin/ipintel.dm
## code/modules/admin/IsBanned.dm
## code/modules/admin/permissionedit.dm
## code/modules/admin/secrets.dm
## code/modules/admin/sql_ban_system.dm
## code/modules/admin/sql_message_system.dm
## code/modules/admin/stickyban.dm
## code/modules/admin/topic.dm
## code/modules/admin/verbs/adminhelp.dm (MessageNoRecipient() cleans its text: a follow-up ahelp reached admins' chat as HTML)
## code/modules/admin/verbs/beakerpanel.dm (a verb hands over to hippie's window: verbs run tg's definition)
## code/modules/admin/verbs/debug.dm (verbs hand over to hippie's windows: verbs run tg's definition)
## code/modules/admin/verbs/individual_logging.dm
## code/modules/admin/verbs/mapping.dm (verbs hand over to hippie's windows: verbs run tg's definition)
## code/modules/admin/verbs/one_click_antag.dm
## code/modules/admin/verbs/randomverbs.dm (a verb hands over to hippie's window: verbs run tg's definition)
## code/modules/antagonists/abductor/equipment/abduction_gear.dm
## code/modules/antagonists/changeling/powers/mutations.dm
## code/modules/antagonists/clockcult/clock_items/clockwork_armor.dm
## code/modules/antagonists/clockcult/clock_items/clock_weapons/ratvarian_spear.dm (a spear that wasn't summoned has no action to reset)
## code/modules/antagonists/clockcult/clock_structures/clockwork_obelisk.dm (user, not usr: null when a bot does it)
## code/modules/antagonists/cult/blood_magic.dm
## code/modules/antagonists/fugitive/fugitive_outfits.dm (the synthetic's eyes go in the synthetic, not the outfit)
## code/modules/antagonists/morph/morph.dm
## code/modules/antagonists/wizard/equipment/spellbook.dm (buttons pressed with nothing there: guards, testkit fuzz_ui)
## code/modules/assembly/holder.dm (user, not usr: null when a bot does it)
## code/modules/assembly/signaler.dm (buttons pressed with nothing there: guards, testkit fuzz_ui)
## code/modules/asset_cache/asset_list.dm
## code/modules/atmospherics/environmental/LINDA_fire.dm (hotspots tell the tile engine when it keeps LINDA's state, tile_engine.dm; update_color() lights the fire by its flames, merged_flames.dm)
## code/modules/atmospherics/environmental/LINDA_system.dm (tile engine neighbour cache; shut doors' tiles pick their side, door_seals.dm; CanAtmosPass() walks both tiles without making contents+T.contents)
## code/modules/atmospherics/environmental/LINDA_turf_tile.dm (a group's turfs skip the overlay update when nothing shows; update_visuals() makes no list for plain air; heat through walls' coefficients go through SUPERCONDUCT_COEFF(), superconduct_cadence.dm)
## code/modules/atmospherics/machinery/airalarm.dm (user, not usr: null when a bot does it)
## code/modules/atmospherics/machinery/atmosmachinery.dm
## code/modules/atmospherics/machinery/components/binary_devices/dp_vent_pump.dm (pipe air marked for the tile engine, pipe_engine.dm)
## code/modules/atmospherics/machinery/components/binary_devices/valve.dm (user, not usr: null when a bot does it)
## code/modules/atmospherics/machinery/components/components_base.dm (update_parents() marks pipe air for the tile engine, pipe_engine.dm)
## code/modules/atmospherics/machinery/components/trinary_devices/mixer.dm (pipe air marked for the tile engine, pipe_engine.dm)
## code/modules/atmospherics/machinery/components/unary_devices/cryo.dm (pipe air marked for the tile engine after the cell uses oxygen or swaps heat, pipe_engine.dm; process_occupant() uses its 2 / efficiency moles of oxygen instead of leaving that much)
## code/modules/atmospherics/machinery/components/unary_devices/thermomachine.dm (pipe air marked for the tile engine, pipe_engine.dm)
## code/modules/atmospherics/machinery/components/unary_devices/vent_pump.dm
## code/modules/atmospherics/machinery/components/unary_devices/vent_scrubber.dm (idle when there's nothing to do; auto_use_power() looks the area up once)
## code/modules/atmospherics/machinery/datum_pipeline.dm (networks only processed when queued; reconcile_gases rewrite; the tile engine evens networks out, pipe_engine.dm)
## code/modules/atmospherics/machinery/pipes/pipes.dm (pipe air marked for the tile engine, pipe_engine.dm)
## code/modules/awaymissions/capture_the_flag.dm
## code/modules/awaymissions/corpse.dm
## code/modules/awaymissions/mission_code/wildwest.dm (user, not usr: null when a bot does it)
## code/modules/awaymissions/signpost.dm (user, not usr: null when a bot does it)
## code/modules/client/client_procs.dm
## code/modules/client/darkmode.dm
## code/modules/client/preferences.dm
## code/modules/client/preferences_savefile.dm
## code/modules/client/verbs/ooc.dm (fit viewport uses DreamSeeker's drawn map size and leaves room for chat)
## code/modules/clothing/clothing.dm (voice-box masks get their toggle button: LAZYADD)
## code/modules/clothing/head/misc_special.dm (user, not usr: null when a bot does it)
## code/modules/clothing/masks/gasmask.dm (user, not usr: null when a bot does it)
## code/modules/clothing/spacesuits/chronosuit.dm (runtime or qdel loop on a bare or deleted thing: guards, testkit sweep)
## code/modules/discord/tgs_commands.dm
## code/modules/error_handler/error_handler.dm (world/Error() tells Bot Shift, a code sweep and the round's runtime ledger of each runtime)
## code/modules/food_and_drinks/drinks/drinks.dm !Should be modularized. Can be done easily.
## code/modules/food_and_drinks/drinks/drinks/drinkingglass.dm
## code/modules/food_and_drinks/food/customizables.dm (Destroy loops with a named var, not ".": rmd's parser stops on it)
## code/modules/food_and_drinks/food/snacks_egg.dm (user, not usr: null when a bot does it)
## code/modules/food_and_drinks/food/snacks_meat.dm (a monkey cube asks the monkey cap before a monkey is made)
## code/modules/holodeck/computer.dm (floorcheck() keeps the holodeck's turfs in a list instead of reading the area every 2 s)
## code/modules/holodeck/items.dm (user, not usr: null when a bot does it)
## code/modules/hydroponics/grown/banana.dm !Should be modularized. Can be done easily.
## code/modules/hydroponics/grown/flowers.dm (user, not usr: null when a bot does it)
## code/modules/hydroponics/grown/nettle.dm (user, not usr: null when a bot does it)
## code/modules/hydroponics/grown/towercap.dm (user, not usr: null when a bot does it)
## code/modules/hydroponics/growninedible.dm (user, not usr: null when a bot does it)
## code/modules/integrated_electronics/subtypes/input.dm
## code/modules/integrated_electronics/subtypes/manipulation.dm
## code/modules/integrated_electronics/subtypes/smart.dm
## code/modules/jobs/job_exp.dm
## code/modules/keybindings/bindings_client.dm (keyDown() ignores a key already held: a held key could come in twice, through a tgui window and from the map)
## code/modules/keybindings/setup.dm
## code/modules/library/lib_items.dm (user, not usr: null when a bot does it)
## code/modules/library/lib_machines.dm
## code/modules/library/random_books.dm
## code/modules/lighting/lighting_object.dm (next to its turf, update_starlight() only when the space isn't lit yet; lighting v2: an opaque turf is drawn as one face in its brightest corner's colour, draw(); draw() leaves luminosity alone when it is the same, and the native engine draws only objects that would look different, lighting_engine.dm native_draw())
## code/modules/lighting/lighting_corner.dm (the tone curve in update_objects(): light past the knee eases toward full instead of being cut off at 1, see ~hippie_defines/lighting_tone.dm)
## code/modules/lighting/lighting_source.dm (lighting v2: falloff_at_coord() takes light_v2_falloff() for lamps, and v2 sheets have keys of their own, see lighting_v2_lamps.dm; a failed native remove or relight fails over to DM; update_corners(): a queued check with what the light sees changed looks again, so a door opening by it lets its light through)
## code/modules/lighting/lighting_turf.dm (native lighting: lighting_build_overlay() hands the corners to the engine, and a failed recalc fails over to DM, lighting_engine.dm)
## code/modules/mapping/map_template.dm (tile engine neighbour cache, tile_engine.dm; a ruin on a level the lobby build is making loads as at startup)
## code/modules/mapping/reader.dm (plain turf-and-area tiles made in _load_impl(); parsing by hippie_map.dll, map_engine.dm)
## code/modules/mapping/space_management/space_reservation.dm
## code/modules/mining/abandoned_crates.dm (user, not usr: null when a bot does it)
## code/modules/mining/equipment/survival_pod.dm !Should be modularized. Can be done easily.
## code/modules/mining/fulton.dm (user, not usr: null when a bot does it)
## code/modules/mining/machine_vending.dm (user, not usr: null when a bot does it)
## code/modules/mob/dead/new_player/new_player.dm
## code/modules/mob/dead/new_player/poll.dm
## code/modules/mob/inventory.dm (a deleted item isn't put in a hand or dropped; the caller goes in the runtime log)
## code/modules/mob/living/blood.dm
## code/modules/mob/living/brain/brain_item.dm
## code/modules/mob/living/carbon/alien/alien.dm !Should be modularized. Can be done easily.
## code/modules/mob/living/carbon/carbon.dm (throw_item() goes by plan_throw(): aim, strength and the toss, hippiestation/code/modules/throwing/throw_skill.dm)
## code/modules/mob/living/carbon/carbon_defense.dm
## code/modules/mob/living/carbon/death.dm !Should be modularized. Can be done easily.
## code/modules/mob/living/carbon/human/examine.dm
## code/modules/mob/living/carbon/human/human.dm !Should be modularized. Can be done easily.
## code/modules/mob/living/carbon/human/human_defense.dm
## code/modules/mob/living/carbon/human/say.dm
## code/modules/mob/living/carbon/human/species.dm
## code/modules/mob/living/carbon/human/species_types/jellypeople.dm
## code/modules/mob/living/carbon/human/species_types/shadowpeople.dm
## code/modules/mob/living/carbon/life.dm
## code/modules/mob/living/carbon/monkey/combat.dm (glide matches the step delay: hippiestation/code/modules/glide/glide_match.dm)
## code/modules/mob/living/carbon/monkey/monkey.dm !Should be modularized. Can be done easily.
## code/modules/mob/living/carbon/update_icons.dm
## code/modules/mob/living/inhand_holder.dm (release() from a holder whose holder was deleted off the map: no forceMove(null), no drop from a deleted mob; a held mob deleted inside it is let go and the holder goes)
## code/modules/mob/living/living.dm 
## code/modules/mob/living/living_defense.dm
## code/modules/mob/living/say.dm
## code/modules/mob/living/silicon/ai/ai.dm
## code/modules/mob/living/silicon/pai/pai_shell.dm
## code/modules/mob/living/silicon/robot/robot.dm
## code/modules/mob/living/simple_animal/bot/bot.dm (scan() shuffles and checks only what's of the type it's after; an EMP'd bot destroyed before it comes back on stays off)
## code/modules/mob/living/simple_animal/bot/construction.dm (honkbot ping callback with TYPE_PROC_REF, not a ".mob/..." path: rmd's parser stops on it)
## code/modules/mob/living/simple_animal/bot/ed209bot.dm (a target somebody else has cuffed isn't stunned again while they're led away)
## code/modules/mob/living/simple_animal/bot/medbot.dm
## code/modules/mob/living/simple_animal/bot/mulebot.dm (user, not usr: null when a bot does it)
## code/modules/mob/living/simple_animal/bot/secbot.dm (a target somebody else has cuffed isn't stunned again while they're led away)
## code/modules/mob/living/simple_animal/friendly/cat.dm (glide matches the step delay: hippiestation/code/modules/glide/glide_match.dm)
## code/modules/mob/living/simple_animal/friendly/dog.dm
## code/modules/mob/living/simple_animal/hostile/headcrab.dm
## code/modules/mob/living/simple_animal/hostile/hostile.dm (GainPatience() on a mob being deleted; DestroyObjectsInDirection() looks only at dense machines and structures; FindHidden() with the target gone; MeleeAction() on a mob deleted while its move slept)
## code/modules/mob/living/simple_animal/hostile/jungle/leaper.dm
## code/modules/mob/living/simple_animal/hostile/megafauna/megafauna.dm (devour() on a body already deleted)
## code/modules/mob/living/simple_animal/hostile/megafauna/bubblegum.dm (glide matches the step delay: hippiestation/code/modules/glide/glide_match.dm; charge_to, where a charge ends, for the bots that see it coming; the hallucination charge skips walls and space, where it stuck itself)
## code/modules/mob/living/simple_animal/hostile/megafauna/hierophant.dm (blink() won't follow a target to another map level: one that jaunted out mid blink_spam() brought it onto the station)
## code/modules/mob/living/simple_animal/hostile/megafauna/drake.dm (crush, fire line and lava fall spread a crowd over ticks; fire and landing hit a mech from their side; the fire arena counts a bot crewman as played, so it gets its safe tiles)
## code/modules/mob/living/simple_animal/hostile/wizard.dm (the exile implant goes in a list)
## code/modules/mob/living/simple_animal/hostile/retaliate/retaliate.dm (keyed enemies, Retaliate() once a second, allies told only new enemies)
## code/modules/mob/living/simple_animal/hostile/megafauna/colossus.dm (the spiral's red flash tells the bots hunting it, as it tells a player; the honk crystal equips the station's Clown job)
## code/modules/mob/living/simple_animal/slime/life.dm (glide matches the step delay: hippiestation/code/modules/glide/glide_match.dm)
## code/modules/mob/living/simple_animal/slime/slime.dm
## code/modules/mob/mob.dm (visible_message() and audible_message() skip the search for hearers when no client is in range)
## code/modules/mob/mob_helpers.dm (findname() skips nulls on the mob list)
## code/modules/mob/mob_movement.dm !Horrible code alert, how did this even get merged?
## code/modules/paperwork/clipboard.dm (user, not usr: null when a bot does it)
## code/modules/paperwork/folders.dm (user, not usr: null when a bot does it)
## code/modules/photography/camera/camera.dm (the tiles in sight as a keyed set)
## code/modules/photography/camera/camera_image_capturing.dm (top of a pile only; flat icons kept by appearance)
## code/modules/plumbing/ducts.dm (user, not usr: null when a bot does it)
## code/modules/power/apc.dm (an outage tells the area once; a healthy APC skips its no-op autoset(), percent() and poweralert() calls, and the cell use-and-give-back that leaves its charge where it was)
## code/modules/power/lighting.dm (user, not usr: null when a bot does it; lighting v2: a tube's glow keeps its strength when v2 dims the fixture's light, update_icon(); fire alarms keep full strength and night shift dims with day, update())
## code/modules/power/singularity/singularity.dm (eat() eats what is in reach and queues the rest for the fast pull loop: hippiestation/code/modules/power/singularity_pull.dm)
## code/modules/power/smes.dm (user, not usr: null when a bot does it)
## code/modules/power/tesla/energy_ball.dm (tesla_zap() draws its bolt with tesla_bolt_draw(): hippiestation/code/modules/power/tesla_looks.dm)
## code/modules/power/turbine.dm (the console's power readout before the turbine first runs)
## code/modules/projectiles/guns/misc/blastcannon.dm (a pinless cannon's pin is made inside it)
## code/modules/projectiles/guns/misc/grenade_launcher.dm (user, not usr: null when a bot does it)
## code/modules/projectiles/pins.dm (a deleted pin undoes what it did to its gun, through gun_remove())
## code/modules/projectiles/projectile/special/curse.dm (runtime or qdel loop on a bare or deleted thing: guards, testkit sweep)
## code/modules/projectiles/projectile/special/hallucination.dm (runtime or qdel loop on a bare or deleted thing: guards, testkit sweep)
## code/modules/projectiles/projectile/special/rocket.dm (the anti-armour hit on a mech comes from the rocket's side)
## code/modules/reagents/chem_splash.dm !Could probably be improved to avoid cutting out the whole tg proc
## code/modules/reagents/chemistry/holder.dm !Same as above. Also log_list(): a transfer is logged with what moved, not "no reagents" when it emptied the source
## code/modules/reagents/chemistry/machinery/chem_dispenser.dm (EMP with no cell)
## code/modules/reagents/chemistry/machinery/chem_master.dm (pills go into a loaded pill bottle, up to its room; the rest on the tray)
## code/modules/reagents/chemistry/machinery/pandemic.dm (buttons pressed with nothing there: guards, testkit fuzz_ui)
## code/modules/reagents/chemistry/reagents/alcohol_reagents.dm
## code/modules/reagents/chemistry/reagents/food_reagents.dm
## code/modules/reagents/chemistry/reagents/other_reagents.dm
## code/modules/reagents/chemistry/reagents/pyrotechnic_reagents.dm (thermite isn't put on turfs its component refuses)
## code/modules/reagents/chemistry/reagents/toxin_reagents.dm
## code/modules/reagents/chemistry/recipes/pyrotechnics.dm !Same as above.
## code/modules/reagents/chemistry/recipes/slime_extracts.dm (delete_extract() on an extract already gone)
## code/modules/reagents/reagent_containers.dm !Could be modularized. (a thrown container that's caught doesn't splash the catcher)
## code/modules/research/machinery/_production.dm (runtime or qdel loop on a bare or deleted thing: guards, testkit sweep)
## code/modules/research/nanites/nanite_chamber_computer.dm (buttons pressed with nothing there: guards, testkit fuzz_ui)
## code/modules/research/nanites/nanite_programmer.dm (buttons pressed with nothing there: guards, testkit fuzz_ui)
## code/modules/research/rdconsole.dm (research_node() says which points are short)
## code/modules/research/techweb/_techweb.dm (recalculate_nodes() and copy_research_to() stop if a techweb is deleted while they sleep)
## code/modules/research/xenobiology/xenobiology.dm (user, not usr: null when a bot does it)
## code/modules/shuttle/assault_pod.dm (user, not usr: null when a bot does it)
## code/modules/shuttle/emergency.dm
## code/modules/spells/spell.dm
## code/modules/station_goals/bsa.dm (buttons pressed with nothing there: guards, testkit fuzz_ui)
## code/modules/surgery/bodyparts/bodyparts.dm
## code/modules/surgery/bodyparts/head.dm
## code/modules/surgery/helpers.dm
## code/modules/surgery/organs/autosurgeon.dm ("the the": BYOND adds the article itself, testkit sweep)
## code/modules/surgery/organs/lungs.dm
## code/modules/surgery/organs/vocal_cords.dm
## code/modules/surgery/tools.dm ("the the": BYOND adds the article itself, testkit sweep)
## code/modules/tgs/ (TGS DMAPI 7.4.0, the upstream files as released; was 5.2.7)
## code/modules/tgui/tgui.dm (no_close: a window with no close button; ui_close() told who closed it; get_json() says when a window is shown for the first time, so the page centres it on the map: tgui-next index.js)
## code/modules/unit_tests/reagent_recipe_collisions.dm
## code/modules/vending/_vending.dm ("the the": BYOND adds the article itself, testkit sweep)
## code/modules/zombie/organs.dm (the infection coming out of a zombie being deleted doesn't turn it back)
## code/modules/power/cell.dm (a cell joins SSobj only if it charges itself)
## code/modules/antagonists/blob/structures/core.dm (a core leaves its overmind's blobs_legit before it forgets the overmind)
## code/modules/antagonists/blob/overmind.dm (an overmind lets go of its strain, which points back at it)
## code/modules/antagonists/blob/powers.dm (the expand verb's name and desc have their numbers typed in, BYOND ignores [] there)
## code/modules/cargo/order.dm (a manifest losing an item from its crate never picks itself)
## code/datums/components/_component.dm (AddComponent() on a deleted datum adds nothing)
## code/modules/detectivework/detective_work.dm (prints, fibers and hidden prints on a deleted atom do nothing)
## code/modules/events/spacevine.dm (a vine is deleted by heat only: it died at any temperature the first time its tile's air was processed)
## code/game/gamemodes/cult/ritual.dm (holy water amount read by its typepath, the old string id always gave 0)
## code/game/objects/items/stacks/sheets/sheet_types.dm (bamboo grinds to carbon by typepath)
## code/modules/power/pipecleaners.dm (pipe cleaners grind to copper by typepath)
## code/datums/helper_datums/teleport.dm (a teleport with some spread, like the jaunter's wormhole, doesn't drop you inside a wall)
