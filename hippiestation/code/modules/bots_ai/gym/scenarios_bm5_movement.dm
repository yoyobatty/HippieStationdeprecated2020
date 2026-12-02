// Bot gym scenarios from the 2026-12-01 bot review, area "movement": movement, pathing, doors, items in hand, hazards, air and self-care.
//
// Each scenario here proves one behaviour fix of the review: it fails on the code before the fix and passes after
// (tools/bot_gym/ab_gym.sh). Anything only the fix adds is reached by name (text2path(), GLOB.vars[]) so the "before" build compiles.
