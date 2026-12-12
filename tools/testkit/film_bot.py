#!/usr/bin/env python3
"""Films one bot through a live round: a testkit server with a bot crew, a real DreamSeeker whose camera orbits the bot as a ghost follows somebody, a frame every
few seconds with what the bot is doing written under it, then an mp4 and a contact sheet to look through for anything off.

Written for the user's "film the miner for any issues" (2026-11-30). --gym films a Bot Gym scenario instead (2026-12-11, the boss
fights): it runs on a testbench server, the camera on the scenario's bot, a few frames a second by shots.ps1, and the video plays at
the speed it was filmed. The client is muted (mute_pid.ps1) and starts minimized without
the keyboard; pictures are taken with PrintWindow, so it never needs to be on top. One DreamSeeker per machine: it refuses while the
user's game is open (client_lane.py).

Usage:
  python tools/testkit/film_bot.py --job "Shaft Miner" [--frames 120] [--every 5] [--speed 2] [--crew 25] [--map hippiestation]
                                   [--name miner] [--keep]   # --keep leaves the server and client running afterwards
  python tools/testkit/film_bot.py --bot "Jude Marlowe" ...    # a bot by name instead of by job
  python tools/testkit/film_bot.py --frames-only DIR           # just stitch frames already taken
  python tools/testkit/film_bot.py --gym "fights the hierophant" [--every 0.25] [--zoom 9] [--name hiero1]
                                   # one run of the scenario (its name or a part of it), filmed till its verdict
  python tools/testkit/film_bot.py --hunt colossus [--every 0.5] [--zoom 9] [--hunt-limit 900] [--name colossus1]
                                   # a real Bot Shift with bot-megafauna=2 (drake, colossus, bubblegum, miner, hierophant, legion).
                                   # It runs flat out on the station, then drops to real time and films the hunter from when it
                                   # gets to Lavaland till it dies, gets home, or --hunt-limit real seconds go by (2026-12-12).
Output: data/previews/film_<name>/ : frame_NNN.png (captioned), film.mp4 (2 frames a second; with --gym, as filmed), sheet.png (a
grid of every --sheet-every frame), log.jsonl (each frame's bot state: goal, step, action, area, position, health, hands), and with
--gym verdict.json (the scenario's result and transcript).
"""
import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import tk  # noqa: E402
import client_lane  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
FFMPEG_GUESS = [r"C:\Users\Keegan Eaton\AppData\Local\Microsoft\WinGet\Packages\yt-dlp.FFmpeg_Microsoft.Winget.Source_8wekyb3d8bbwe\ffmpeg-N-127043-g5a54fcf75e-win64-gpl\bin\ffmpeg.exe"]


def ffmpeg():
	from shutil import which
	found = which("ffmpeg")
	if found:
		return found
	for p in FFMPEG_GUESS:
		if os.path.exists(p):
			return p
	return None


def mute(pid):
	res = subprocess.run(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", os.path.join(HERE, "mute_pid.ps1"), str(pid)],
		capture_output=True, text=True)
	return res.stdout.strip()


def find_bot(server, job=None, name=None):
	for b in server.call("bots") or []:
		if name and b.get("bot") == name:
			return b
		if job and b.get("job") == job and b.get("stat") == 0:
			return b
	return None


def caption(brief, i, t0):
	if not brief:
		return "frame %d: the bot is gone" % i
	hands = ", ".join(h for h in brief.get("hands") or [] if h) or "empty hands"
	return "%03d  +%ds  %s (%s)  %s  hp %s\n%s / %s / %s  ->  %s\n%s" % (i, int(time.time() - t0), brief.get("bot"), brief.get("job"),
		brief.get("area"), brief.get("health"), brief.get("state"), brief.get("goal") or "-", brief.get("step") or "-",
		brief.get("target") or "-", hands)


def stamp(png, text, crop=None):
	from PIL import Image, ImageDraw
	img = Image.open(png).convert("RGB")
	if crop:
		x, y, w, h = crop
		img = img.crop((x, y, x + w, y + h))
	lines = text.split("\n")
	h = 14 * len(lines) + 8
	out = Image.new("RGB", (img.width, img.height + h), (0, 0, 0))
	out.paste(img, (0, 0))
	d = ImageDraw.Draw(out)
	for n, line in enumerate(lines):
		d.text((6, img.height + 4 + 14 * n), line, fill=(230, 230, 230))
	out.save(png)


def stitch(folder, sheet_every=6, fps=2):
	frames = sorted(f for f in os.listdir(folder) if f.startswith("frame_") and f.endswith(".png"))
	if not frames:
		return None, None
	from PIL import Image
	# the same size for every frame (a resized window would break the video)
	first = Image.open(os.path.join(folder, frames[0]))
	W, H = first.size
	for f in frames:
		im = Image.open(os.path.join(folder, f))
		if im.size != (W, H):
			im.convert("RGB").resize((W, H)).save(os.path.join(folder, f))
	video = None
	ff = ffmpeg()
	if ff:
		video = os.path.join(folder, "film.mp4")
		pattern = "frame_%05d.png" if len(frames[0]) == len("frame_00000.png") else "frame_%03d.png"
		subprocess.run([ff, "-y", "-loglevel", "error", "-framerate", "%g" % fps, "-i", os.path.join(folder, pattern),
			"-vf", "pad=ceil(iw/2)*2:ceil(ih/2)*2", "-pix_fmt", "yuv420p", video], check=False)
	pick = frames[::max(1, sheet_every)][:30]
	cols = 5
	rows = (len(pick) + cols - 1) // cols
	scale = 0.4
	tw, th = int(W * scale), int(H * scale)
	sheet = Image.new("RGB", (tw * cols, th * rows), (0, 0, 0))
	for n, f in enumerate(pick):
		im = Image.open(os.path.join(folder, f)).convert("RGB").resize((tw, th))
		sheet.paste(im, ((n % cols) * tw, (n // cols) * th))
	sheet_path = os.path.join(folder, "sheet.png")
	sheet.save(sheet_path)
	return video, sheet_path


def gym_bot(server):
	for b in server.call("bots") or []:
		if (b.get("bot") or "").startswith("Gym "):
			return b
	return None


def boss_brief(server, paths=("/mob/living/simple_animal/hostile/megafauna", "/mob/living/simple_animal/hostile/asteroid")):
	"""The scenario's megafauna (or whatever beast is about): name and health, for the caption. None if there's none."""
	for path in paths:
		# The arena's cleared once the verdict's in, and a boss found a moment ago can be gone by the "get".
		try:
			found = (server.call("find", type=path, limit=1) or {}).get("found") or []
			if found:
				got = server.call("get", ref=found[0]["ref"], vars=["health", "maxHealth", "stat", "x", "y", "z"]) or {}
				v = got.get("vars", got)
				return {"name": found[0].get("name"), "health": v.get("health"), "max": v.get("maxHealth"), "stat": v.get("stat"),
					"at": [v.get("x"), v.get("y"), v.get("z")] if v.get("x") else None}
		except tk.TestkitError:
			return None
	return None


def gym_caption(brief, boss, t):
	if not brief:
		return "+%.1fs  the bot is gone" % t
	hands = ", ".join(h for h in brief.get("hands") or [] if h) or "empty hands"
	foe = "%s %s/%s" % (boss["name"], boss["health"], boss["max"]) if boss else "no boss"
	me, it = brief.get("at"), (boss or {}).get("at")
	if me and it and me[2] == it[2]:
		foe += "  %d tiles" % max(abs(me[0] - it[0]), abs(me[1] - it[1]))
	where = "  %s %s" % (brief.get("area") or "", ",".join(str(v) for v in me)) if me else ""
	return "+%.1fs  miner hp %s   %s%s\n%s / %s / %s  ->  %s\n%s" % (t, brief.get("health"), foe, where, brief.get("state"),
		brief.get("goal") or "-", brief.get("step") or "-", brief.get("target") or "-", hands)


def film_gym(args, folder):
	"""One run of a gym scenario on a testbench server, filmed from start to verdict."""
	tk.build(quiet=True)
	server = tk.start(map_name="testbench")
	print("server on port %d" % server.port, flush=True)
	shots = None
	stop_file = os.path.join(folder, "stop")
	if os.path.exists(stop_file):
		os.remove(stop_file)
	verdict = None
	try:
		pid = client_lane.connect(server)
		print(mute(pid), flush=True)
		job = server.call("gym_run", wait=False, name=args.gym, runs=1)["job"]
		deadline = time.time() + 120
		brief = None
		while time.time() < deadline and not brief:
			time.sleep(0.5)
			brief = gym_bot(server)
		if not brief:
			print("the scenario's bot never turned up")
			return 1
		view = {"follow": brief["ref"]}
		if args.zoom:
			view["zoom"] = args.zoom
		server.call("client_view", **view)
		time.sleep(1.5)
		print("filming %s" % brief["bot"], flush=True)
		shots = subprocess.Popen(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", os.path.join(HERE, "shots.ps1"),
			str(pid), folder, str(int(args.every * 1000)), stop_file])
		t0 = time.time()
		boss = None
		last_boss = 0
		ended_at = None
		with open(os.path.join(folder, "log.jsonl"), "w") as log:
			while True:
				now = time.time()
				brief = gym_bot(server) or brief
				if now - last_boss > 1:
					boss = boss_brief(server)
					last_boss = now
				log.write(json.dumps({"t": round(now - t0, 2), "unix_ms": int(now * 1000), "bot": brief, "boss": boss}) + "\n")
				log.flush()
				if ended_at is None:
					answer = server.raw("job", id=job)
					result = answer.get("result")
					if not (isinstance(result, dict) and result.get("pending")):
						verdict = result
						ended_at = now
				elif now - ended_at > 3:
					break  # a few seconds after the verdict, then the arena goes
				if now - t0 > args.gym_limit:
					print("still going after %d s, stopping" % args.gym_limit)
					break
				time.sleep(0.25)
	finally:
		with open(stop_file, "w") as f:
			f.write("stop")
		if shots:
			try:
				shots.wait(timeout=30)
			except subprocess.TimeoutExpired:
				shots.kill()
		if not args.keep:
			try:
				client_lane.close(server)
			except Exception as e:  # noqa: BLE001
				print("closing the client: %s" % e)
			tk.stop(server)
	with open(os.path.join(folder, "verdict.json"), "w") as f:
		json.dump(verdict, f, indent=1)
	print("verdict: %s" % json.dumps(verdict)[:400])
	return finish_gym_film(folder, args.crop, args.sheet_every)


HUNT_BOSSES = {"drake": "dragon", "colossus": "colossus", "bubblegum": "bubblegum", "miner": "blood_drunk_miner",
	"hierophant": "hierophant", "legion": "legion"}
HUNT_CREW = "Shaft_Miner*2,Quartermaster,Cargo_Technician,Medical_Doctor,Assistant*2"


def bot_named(server, name):
	for b in server.call("bots") or []:
		if b.get("bot") == name:
			return b
	return None


def on_lavaland(brief, lava_z):
	# is_mining_level() is a macro, so it can't be called from here. The boss is on Lavaland, so its z does instead.
	at = brief and brief.get("at")
	return bool(at) and at[2] == lava_z


def film_hunt(args, folder):
	"""A real Bot Shift's boss hunt, filmed on Lavaland."""
	boss_path = "/mob/living/simple_animal/hostile/megafauna/" + HUNT_BOSSES[args.hunt]
	tk.build(quiet=True)
	params = "bot-shift=90&bot-crew=%s&bot-megafauna=2&bot-megafauna-boss=%s" % (HUNT_CREW, args.hunt)
	server = tk.start(map_name=args.map, speed=0, params=params)
	print("server on port %d" % server.port, flush=True)
	shots = None
	stop_file = os.path.join(folder, "stop")
	if os.path.exists(stop_file):
		os.remove(stop_file)
	try:
		# The hunter is the miner whose goal is the hunt. On the way down it's a trek_to with the hunt put aside, so it's
		# followed by name after that.
		# The hunter is named in game.log as the shift kits it out. That log goes on from earlier servers on this port, so only lines
		# after what's there now count.
		game_log = os.path.join(tk.ROOT, "data", "logs", "testkit_%d" % server.port, "game.log")
		seen = os.path.getsize(game_log) if os.path.exists(game_log) else 0
		deadline = time.time() + args.wait_for
		who = None
		slowed = False
		while time.time() < deadline and not who:
			time.sleep(0.5)
			# Flat out only till the crew's in. One whole hunt, out and back by jaunter, went by between two looks.
			if not slowed and server.call("bots"):
				server.call("speed", speed=2)
				slowed = True
			if os.path.exists(game_log):
				with open(game_log, "rb") as f:
					f.seek(seen)
					for line in f.read().decode("utf-8", "replace").splitlines():
						m = re.search(r"BOT AI: ([^:]+): MEGAFAUNA: bot-megafauna=2: kitted out", line)
						if m:
							who = m.group(1)
		if not who:
			print("no hunter turned up in %d s" % args.wait_for)
			return 1
		print("hunter: %s" % who, flush=True)
		boss = boss_brief(server, (boss_path,))
		if not boss or not boss.get("at"):
			print("no %s on Lavaland" % args.hunt)
			return 1
		lava_z = boss["at"][2]
		brief = None
		while time.time() < deadline + 600:
			brief = bot_named(server, who)
			if not brief or brief.get("stat") == 2 or on_lavaland(brief, lava_z):
				break
			time.sleep(0.5)
		if not brief or brief.get("stat") == 2:
			print("the hunter died before Lavaland")
			return 1
		server.call("speed", speed=1)
		pid = client_lane.connect(server)
		print(mute(pid), flush=True)
		view = {"follow": "bot:" + who}
		if args.zoom:
			view["zoom"] = args.zoom
		server.call("client_view", **view)
		time.sleep(1.5)
		print("filming %s on Lavaland at %s" % (who, brief.get("at")), flush=True)
		shots = subprocess.Popen(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", os.path.join(HERE, "shots.ps1"),
			str(pid), folder, str(int(args.every * 1000)), stop_file])
		t0 = time.time()
		boss = None
		last_boss = 0
		ended_at = None
		ending = None
		home_since = None
		last_mute = t0
		with open(os.path.join(folder, "log.jsonl"), "w") as log:
			while True:
				now = time.time()
				brief = bot_named(server, who) or brief
				if now - last_boss > 1:
					boss = boss_brief(server, (boss_path,))
					last_boss = now
				log.write(json.dumps({"t": round(now - t0, 2), "unix_ms": int(now * 1000), "bot": brief, "boss": boss}) + "\n")
				log.flush()
				if now - last_mute > 30:
					mute(pid)
					last_mute = now
				if ended_at is None:
					if brief.get("stat") == 2:
						ending, ended_at = "the hunter died", now
					elif not on_lavaland(brief, lava_z):
						home_since = home_since or now
						if now - home_since > 20:
							ending, ended_at = "the hunter is back off Lavaland", now
					else:
						home_since = None
					if now - t0 > args.hunt_limit:
						ending, ended_at = "still going after %d s" % args.hunt_limit, now
				elif now - ended_at > 6:
					break
				time.sleep(0.25)
		print(ending, flush=True)
		with open(os.path.join(folder, "verdict.json"), "w") as f:
			json.dump({"hunter": who, "boss": args.hunt, "ending": ending, "seconds": round(time.time() - t0)}, f, indent=1)
	finally:
		with open(stop_file, "w") as f:
			f.write("stop")
		if shots:
			try:
				shots.wait(timeout=30)
			except subprocess.TimeoutExpired:
				shots.kill()
		if not args.keep:
			try:
				client_lane.close(server)
			except Exception as e:  # noqa: BLE001
				print("closing the client: %s" % e)
			tk.stop(server)
			# The next film on this port writes over these.
			logs = os.path.join(tk.ROOT, "data", "logs", "testkit_%d" % server.port)
			for f in ("game.log", "attack.log", "bot_trace.log.zst", "bot_telemetry.jsonl.zst"):
				if os.path.exists(os.path.join(logs, f)):
					shutil.copy(os.path.join(logs, f), folder)
	return finish_gym_film(folder, args.crop, args.sheet_every)


def finish_gym_film(folder, crop=None, sheet_every=6):
	"""Captions a --gym film's frames from its log.jsonl and makes the video at the rate they were taken. Run again on a folder by
	--frames-only (a film whose run stopped half way still has its frames, times.txt and log)."""
	# Each frame gets the caption of the state read nearest its time.
	entries = [json.loads(line) for line in open(os.path.join(folder, "log.jsonl"))]
	times = {}
	for line in open(os.path.join(folder, "times.txt")):
		bits = line.split()
		if len(bits) == 2:
			times[int(bits[0])] = int(bits[1])
	for n, ms in sorted(times.items()):
		png = os.path.join(folder, "frame_%05d.png" % n)
		if not os.path.exists(png) or not entries:
			continue
		e = min(entries, key=lambda x: abs(x["unix_ms"] - ms))
		stamp(png, gym_caption(e["bot"], e["boss"], (ms - entries[0]["unix_ms"]) / 1000.0), crop)
	elapsed = (max(times.values()) - min(times.values())) / 1000.0 if times else 0
	fps = len(times) / max(1.0, elapsed)
	video, sheet = stitch(folder, sheet_every, fps=round(fps, 2))
	print("%d frames over %d s (%.1f a second)\nvideo %s\nsheet %s" % (len(times), elapsed, fps, video, sheet))
	return 0


def main(argv):
	ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
	ap.add_argument("--job")
	ap.add_argument("--bot")
	ap.add_argument("--frames", type=int, default=120)
	ap.add_argument("--every", type=float, default=5.0, help="real seconds between frames")
	ap.add_argument("--speed", default=None, help="timewarp (game speed-up), e.g. 2")
	ap.add_argument("--crew", type=int, default=25)
	ap.add_argument("--map", default="hippiestation")
	ap.add_argument("--zoom", default=None, help="client view range, e.g. 9")
	ap.add_argument("--name", default=None)
	ap.add_argument("--wait-for", type=int, default=240, help="real seconds to wait for the bot to turn up")
	ap.add_argument("--sheet-every", type=int, default=6)
	ap.add_argument("--keep", action="store_true")
	ap.add_argument("--frames-only")
	ap.add_argument("--gym", help="a Bot Gym scenario's name, or a part of it: one run of it, filmed")
	ap.add_argument("--gym-limit", type=int, default=600, help="real seconds at most for --gym")
	ap.add_argument("--crop", default=None, help="x,y,w,h of the window to keep, e.g. the map pane: 10,50,1276,1290")
	ap.add_argument("--hunt", choices=sorted(HUNT_BOSSES), help="a real Bot Shift boss hunt (bot-megafauna=2), filmed on Lavaland")
	ap.add_argument("--hunt-limit", type=int, default=900, help="real seconds at most of filming for --hunt")
	args = ap.parse_args(argv)
	if args.crop:
		args.crop = tuple(int(v) for v in args.crop.split(","))
	if args.zoom and args.zoom.isdigit():
		args.zoom = int(args.zoom)  # change_view() takes a number or "WxH", and "9" as text is neither
	if args.frames_only:
		if os.path.exists(os.path.join(args.frames_only, "times.txt")):
			return finish_gym_film(args.frames_only, args.crop, args.sheet_every)
		print(stitch(args.frames_only, args.sheet_every))
		return 0
	if not args.job and not args.bot and not args.gym and not args.hunt:
		ap.error("--job, --bot, --gym or --hunt")
	name = args.name or (args.bot or args.job or args.gym or "hunt_" + (args.hunt or "")).lower().replace(" ", "_")
	folder = os.path.join(tk.ROOT, "data", "previews", "film_" + name)
	os.makedirs(folder, exist_ok=True)
	for f in os.listdir(folder):
		if f.startswith("frame_") or f in ("log.jsonl", "film.mp4", "sheet.png", "times.txt", "verdict.json"):
			os.remove(os.path.join(folder, f))
	if args.gym:
		return film_gym(args, folder)
	if args.hunt:
		return film_hunt(args, folder)

	tk.build(quiet=True)
	server = tk.start(map_name=args.map, speed=args.speed, params="testkit-crew=%d&testkit-round-end" % args.crew)
	print("server on port %d" % server.port, flush=True)
	try:
		deadline = time.time() + args.wait_for
		brief = None
		while time.time() < deadline:
			brief = find_bot(server, args.job, args.bot)
			if brief:
				break
			time.sleep(5)
		if not brief:
			print("no %s turned up in %d s" % (args.bot or args.job, args.wait_for))
			return 1
		who = brief["bot"]
		print("filming %s (%s)" % (who, brief.get("job")), flush=True)
		pid = client_lane.connect(server)
		print(mute(pid), flush=True)
		t0 = time.time()
		with open(os.path.join(folder, "log.jsonl"), "w") as log:
			for i in range(args.frames):
				brief = find_bot(server, None, who)
				view = {"follow": "bot:" + who}  # the camera orbits the bot, as a ghost follows somebody (testkit_client.dm)
				if args.zoom:
					view["zoom"] = args.zoom
				try:
					server.call("client_view", **view)
				except tk.TestkitError as e:
					print("view: %s" % e)
				time.sleep(0.8)
				png = os.path.join(folder, "frame_%03d.png" % i)
				res = subprocess.run(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", os.path.join(HERE, "shot.ps1"), str(pid), png],
					capture_output=True, text=True)
				if "ok" in res.stdout:
					stamp(png, caption(brief, i, t0), args.crop)
				log.write(json.dumps({"i": i, "t": round(time.time() - t0, 1), "bot": brief}) + "\n")
				log.flush()
				if i % 10 == 0:
					mute(pid)  # sessions a game opens later (music, ambience) start unmuted
					print("frame %d: %s" % (i, caption(brief, i, t0).split("\n")[1]), flush=True)
				if not brief or brief.get("stat") == 2:
					print("the bot died or is gone at frame %d" % i)
					break
				time.sleep(max(0, args.every - 1.5))
	finally:
		if not args.keep:
			try:
				client_lane.close(server)
			except Exception as e:  # noqa: BLE001
				print("closing the client: %s" % e)
			tk.stop(server)
	video, sheet = stitch(folder, args.sheet_every)
	print("frames in %s\nvideo %s\nsheet %s" % (folder, video, sheet))
	return 0


if __name__ == "__main__":
	sys.exit(main(sys.argv[1:]))
