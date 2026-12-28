#!/usr/bin/env python3
"""Films a whole Bot Shift's trouble instead of one bot (film_bot.py): a real DreamSeeker whose camera cuts to whichever traitor is
fighting, then to whoever is down and waiting for help, or stays with the engine. For seeing how crew die, when the counts say only
how many (2026-12-27: 148 traitor kills on one build, 179 on the other, and nothing in the logs to say why).

The shift runs flat out until the first traitor has been to its uplink, then at --speed while it's filmed. Every frame's caption says
who's on camera, what it's doing, and the last blow. Each death goes in moments.json with its time in the film.

Usage:
  python tools/testkit/film_action.py --name new1 --dmb actioncam_new.dmb [--watch fights|casualties|engine] [--map metastation]
         [--traitors 4] [--plan rampage] [--minutes 25] [--speed 1] [--every 0.25] [--limit 420] [--zoom 9] [--seed N]
  python tools/testkit/film_action.py --cut FOLDER [--before 10] [--after 2] [--tiles 12]   # a strip for each death in it
--dmb: a testkit build (tk.py build) in the repo's root, so a build of an older commit can be filmed too. Default testkit.mdme.dmb.
Output: data/previews/action_<name>/: frame_NNNNN.jpg (captioned), times.txt, log.jsonl (every bot, four times a second),
events.jsonl, moments.json, game.log, attack.log, moment_NN_<victim>.png. The client is muted, minimized and never takes the keyboard.
One DreamSeeker per machine: it refuses while the user's game is open.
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
from film_bot import mute  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
FIGHT_FRESH = 4.0  # seconds a blow keeps the camera on its fight
MIN_HOLD = 2.5  # and the least time on anybody, or it can't be followed
CASUALTY_HP = 0
# What a traitor's log says when there's something to film
LOUD = {"fights": r"off the uplink|the game's up", "casualties": r"off the uplink|the game's up", "engine": r"goal .*sabotage_engine succeeded"}


class Director:
	"""Who the camera should be on, from what's just happened."""

	def __init__(self, watch):
		self.watch = watch
		self.ref = None
		self.since = 0
		self.why = ""
		self.fights = {}  # traitor ref -> when it last hit or was hit
		self.down_since = {}

	def blows(self, events, traitors, people, now):
		for e in events:
			# The attack log has chemicals poured from beaker to beaker in it too
			if e.get("k") != "attack" or e.get("target_ref") not in people or e.get("by_ref") not in people:
				continue
			for ref in (e.get("by_ref"), e.get("target_ref")):
				if ref in traitors and e.get("by_ref") != e.get("target_ref"):
					self.fights[ref] = now

	def pick(self, bots, traitors, now):
		alive = {b["ref"]: b for b in bots if b.get("stat") != 2}
		for ref, b in alive.items():
			if (b.get("health") or 0) <= CASUALTY_HP and ref not in traitors:
				self.down_since.setdefault(ref, now)
			else:
				self.down_since.pop(ref, None)
		for ref in [r for r in self.down_since if r not in alive]:
			del self.down_since[ref]
		choice = None
		if self.watch == "engine":
			for goal in ("setup_supermatter", "sabotage_engine"):
				hands = [b for b in alive.values() if goal in (b.get("goal") or "")]
				if hands:
					keep = next((b for b in hands if b["ref"] == self.ref), hands[0])
					choice = (keep["ref"], goal)
					break
		fresh = sorted(((t, r) for r, t in self.fights.items() if now - t < FIGHT_FRESH and r in alive), reverse=True)
		down = sorted(self.down_since.items(), key=lambda q: q[1])
		if not choice:
			fight = (fresh[0][1], "fighting") if fresh else None
			if fight and any(r == self.ref for _, r in fresh):
				fight = (self.ref, "fighting")
			hurt = None
			if down:
				ref = self.ref if self.ref in self.down_since else down[-1][0]
				hurt = (ref, "down for %d s" % (now - self.down_since[ref]))
			choice = (hurt or fight) if self.watch == "casualties" else (fight or hurt)
		if not choice:
			# Nobody at it: the traitor nearest somebody it could go for
			best = None
			for ref in traitors:
				b = alive.get(ref)
				if not b or not b.get("at"):
					continue
				near = min((max(abs(b["at"][0] - c["at"][0]), abs(b["at"][1] - c["at"][1])) for c in alive.values()
					if c["ref"] not in traitors and c.get("at") and c["at"][2] == b["at"][2]), default=999)
				near -= 3 if ref == self.ref else 0
				if best is None or near < best[0]:
					best = (near, ref)
			choice = (best[1], "looking for somebody") if best else None
		if not choice:
			return self.ref
		if choice[0] != self.ref and self.ref in alive and now - self.since < MIN_HOLD:
			return self.ref
		if choice[0] != self.ref:
			self.since = now
		self.ref, self.why = choice
		return self.ref


def caption(e, t):
	b = e.get("bot")
	if not b:
		return "+%.1fs  nobody to film" % t
	hands = ", ".join(h for h in b.get("hands") or [] if h) or "empty hands"
	who = "%s%s (%s)" % ("TRAITOR " if e.get("traitor") else "", b.get("bot"), b.get("job"))
	near = "  |  near: " + ", ".join(e.get("near") or []) if e.get("near") else ""
	return "+%.1fs  %s  hp %s  %s  [%s]\n%s / %s / %s -> %s   holding %s\nlast blow: %s%s" % (t, who, b.get("health"), b.get("area"), e.get("why"),
		b.get("state"), b.get("goal") or "-", b.get("step") or "-", b.get("target") or "-", hands, e.get("blow") or "-", near)


def read_times(folder):
	out = {}
	for line in open(os.path.join(folder, "times.txt")):
		bits = line.split()
		if len(bits) == 2:
			out[int(bits[0])] = int(bits[1])
	return out


def finish(folder, crop):
	"""Captions the frames and turns them into JPEGs."""
	from PIL import Image, ImageDraw
	entries = [json.loads(line) for line in open(os.path.join(folder, "log.jsonl"))]
	times = read_times(folder)
	if not entries or not times:
		print("nothing filmed")
		return 1
	t0 = entries[0]["unix_ms"]
	at = 0
	for n, ms in sorted(times.items()):
		png = os.path.join(folder, "frame_%05d.png" % n)
		if not os.path.exists(png):
			continue
		while at + 1 < len(entries) and abs(entries[at + 1]["unix_ms"] - ms) <= abs(entries[at]["unix_ms"] - ms):
			at += 1
		img = Image.open(png).convert("RGB")
		if crop:
			x, y, w, h = crop
			img = img.crop((x, y, min(img.width, x + w), min(img.height, y + h)))
		lines = caption(entries[at], (ms - t0) / 1000.0).split("\n")
		out = Image.new("RGB", (img.width, img.height + 14 * len(lines) + 8), (0, 0, 0))
		out.paste(img, (0, 0))
		d = ImageDraw.Draw(out)
		for i, line in enumerate(lines):
			d.text((6, img.height + 4 + 14 * i), line, fill=(230, 230, 230))
		out.save(png[:-4] + ".jpg", quality=85)
		os.remove(png)
	print("%d frames in %s" % (len(times), folder))
	return 0


def cut(folder, before, after, tiles, cols=4, scale=0.62):
	"""A strip of frames for each death that was on camera, or near it."""
	from PIL import Image
	times = read_times(folder)
	moments = json.load(open(os.path.join(folder, "moments.json")))
	t0 = moments["t0_ms"]
	made = []
	for i, m in enumerate(moments["deaths"]):
		if not m.get("filmed"):
			continue
		pick = [n for n, ms in sorted(times.items()) if m["t"] - before <= (ms - t0) / 1000.0 <= m["t"] + after
			and os.path.exists(os.path.join(folder, "frame_%05d.jpg" % n))]
		if not pick:
			continue
		step = max(1, len(pick) // tiles)
		pick = pick[::-1][::step][:tiles][::-1]
		ims = [Image.open(os.path.join(folder, "frame_%05d.jpg" % n)) for n in pick]
		w, h = int(ims[0].width * scale), int(ims[0].height * scale)
		sheet = Image.new("RGB", (w * cols, h * ((len(ims) + cols - 1) // cols)))
		for k, im in enumerate(ims):
			sheet.paste(im.resize((w, h), Image.LANCZOS), ((k % cols) * w, (k // cols) * h))
		out = os.path.join(folder, "moment_%02d_%s.png" % (i, re.sub(r"\W+", "_", m["name"])))
		sheet.save(out)
		made.append(out)
		print("%s  +%.0fs  %s" % (os.path.basename(out), m["t"], m["what"]))
	return made


def film(args, folder):
	results = os.path.join(folder, "shift")
	os.makedirs(results, exist_ok=True)
	params = "bot-shift=%d&bot-antags=traitor*%d&bot-traitor-plan=%s&bot-results=%s/" % (args.minutes, args.traitors, args.plan,
		os.path.relpath(results, tk.ROOT).replace("\\", "/"))
	if args.params:
		params += "&" + args.params
	server = tk.start(map_name=args.map, speed=0, seed=args.seed, params=params, dmb=os.path.join(tk.ROOT, args.dmb))
	print("server on port %d" % server.port, flush=True)
	logs = os.path.join(tk.ROOT, "data", "logs", "testkit_%d" % server.port)
	game_log = os.path.join(logs, "game.log")
	# The logs folder is the port's, and an earlier film's lines are still in it
	begins = {n: os.path.getsize(os.path.join(logs, n)) if os.path.exists(os.path.join(logs, n)) else 0 for n in ("game.log", "attack.log")}
	read_from = begins["game.log"]
	stop_file = os.path.join(folder, "stop")
	shots = None
	names, loud = set(), False
	deaths = []
	t0 = None
	try:
		pid = client_lane.connect(server)
		print(mute(pid), flush=True)

		def read_log():
			nonlocal read_from, loud
			if not os.path.exists(game_log):
				return
			with open(game_log, "rb") as f:
				f.seek(read_from)
				chunk = f.read()
			end = chunk.rfind(b"\n") + 1
			read_from += end
			for line in chunk[:end].decode("utf-8", "replace").splitlines():
				m = re.search(r"BOT AI: ([^:]+): (.*)", line)
				if not m:
					continue
				if m.group(2).startswith("I'm a traitor"):
					names.add(m.group(1))
				if m.group(1) in names and re.search(LOUD[args.watch], m.group(2)):
					loud = True

		deadline = time.time() + args.wait_for
		refs = {}
		while time.time() < deadline:
			read_log()
			for b in server.call("bots") or []:
				if b["bot"] in names and b["bot"] not in refs:
					refs[b["bot"]] = b["ref"]
			if loud and len(refs) >= len(names) > 0:
				break
			time.sleep(0.2)
		if not loud:
			print("no traitor went to its uplink in %d s" % args.wait_for)
			return 1
		server.call("speed", speed=args.speed)
		server.call("client_view", zoom=args.zoom)
		print("traitors: %s" % ", ".join(sorted(names)), flush=True)
		print("client: %s" % json.dumps(server.call("client_info")), flush=True)
		traitors = set(refs.values())
		seq = server.call("events", limit=1)["seq"]
		director = Director(args.watch)
		shots = subprocess.Popen(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", os.path.join(HERE, "shots.ps1"),
			str(pid), folder, str(int(args.every * 1000)), stop_file, "-WholeWindow"])
		t0 = time.time()
		last_mute, blow, following = t0, None, None
		with open(os.path.join(folder, "log.jsonl"), "w") as log:
			while time.time() - t0 < args.limit:
				now = time.time()
				bots = server.call("bots") or []
				answer = server.call("events", since=seq, kinds=["attack", "death", "explosion"], limit=500)
				seq = answer["seq"]
				events = answer["events"]
				director.blows(events, traitors, {b["ref"] for b in bots}, now)
				ref = director.pick(bots, traitors, now)
				by_ref = {b["ref"]: b for b in bots}
				me = by_ref.get(ref)
				if ref and ref != following:
					try:
						server.call("client_view", follow=ref, zoom=args.zoom)
						following = ref
					except tk.TestkitError as e:
						print("view: %s" % e)
				near = []
				if me and me.get("at"):
					for b in bots:
						if b["ref"] != ref and b.get("at") and b["at"][2] == me["at"][2] and max(abs(b["at"][0] - me["at"][0]),
								abs(b["at"][1] - me["at"][1])) <= args.zoom:
							near.append("%s%s %s" % ("T:" if b["ref"] in traitors else "", b["bot"], "dead" if b.get("stat") == 2 else round(b.get("health") or 0)))
				for e in events:
					if e["k"] == "attack" and ref in (e.get("by_ref"), e.get("target_ref")):
						blow = "%s > %s: %s" % (e.get("by"), e.get("target"), (e.get("what") or "")[:90])
					if e["k"] == "death" and e.get("bot"):
						at = me and me.get("at")
						there = bool(at and e.get("at") and e["at"][2] == at[2] and max(abs(e["at"][0] - at[0]), abs(e["at"][1] - at[1])) <= args.zoom)
						what = "%s%s (%s) by %s: brute %d burn %d oxy %d" % ("TRAITOR " if e["ref"] in traitors else "", e["name"], e.get("job"),
							e.get("killer"), e.get("brute") or 0, e.get("burn") or 0, e.get("oxy") or 0)
						deaths.append({"t": round(now - t0, 1), "name": e["name"], "traitor": e["ref"] in traitors, "filmed": there, "at": e.get("at"), "what": what})
						print("+%ds %s%s" % (now - t0, what, "" if there else "  (off camera)"), flush=True)
				log.write(json.dumps({"unix_ms": int(now * 1000), "bot": me, "traitor": ref in traitors, "why": director.why, "blow": blow,
					"near": near[:7], "all": [[b["bot"], b.get("at"), round(b.get("health") or 0), b.get("stat"), b.get("goal"), b.get("hands")] for b in bots]}) + "\n")
				if now - last_mute > 30:
					mute(pid)
					last_mute = now
				if not any(b["ref"] in traitors and b.get("stat") != 2 for b in bots) and not director.down_since:
					print("every traitor's dead", flush=True)
					time.sleep(2)
					break
				time.sleep(max(0, 0.25 - (time.time() - now)))
	finally:
		with open(stop_file, "w") as f:
			f.write("stop")
		if shots:
			try:
				shots.wait(timeout=30)
			except subprocess.TimeoutExpired:
				shots.kill()
		try:
			client_lane.close(server)
		except Exception as e:  # noqa: BLE001
			print("closing the client: %s" % e)
		tk.stop(server)
		if t0:
			with open(os.path.join(folder, "moments.json"), "w") as f:
				json.dump({"t0_ms": int(t0 * 1000), "dmb": args.dmb, "map": args.map, "traitors": sorted(names), "deaths": deaths}, f, indent=1)
		events_file = os.path.join(tk.DATA, str(server.port), "events.jsonl")
		if os.path.exists(events_file):
			shutil.copy(events_file, folder)
		for n, start in begins.items():
			if os.path.exists(os.path.join(logs, n)):
				with open(os.path.join(logs, n), "rb") as f, open(os.path.join(folder, n), "wb") as out:
					f.seek(start)
					shutil.copyfileobj(f, out)
	return 0


def main(argv):
	ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
	ap.add_argument("--name")
	ap.add_argument("--dmb", default="testkit.mdme.dmb")
	ap.add_argument("--watch", choices=("fights", "casualties", "engine"), default="fights")
	ap.add_argument("--map", default="metastation")
	ap.add_argument("--traitors", type=int, default=4)
	ap.add_argument("--plan", default="rampage")
	ap.add_argument("--minutes", type=int, default=25)
	ap.add_argument("--speed", type=float, default=1)
	ap.add_argument("--every", type=float, default=0.25, help="real seconds between frames")
	ap.add_argument("--limit", type=int, default=420, help="real seconds of filming at most")
	ap.add_argument("--wait-for", type=int, default=240, help="real seconds to wait for a traitor to go loud")
	ap.add_argument("--zoom", type=int, default=9)
	ap.add_argument("--seed")
	ap.add_argument("--params", default="", help="more world params, a=1&b=2")
	ap.add_argument("--crop", default="36,62,906,906", help="x,y,w,h of the window to keep, or none")
	ap.add_argument("--cut", metavar="FOLDER")
	ap.add_argument("--before", type=float, default=10)
	ap.add_argument("--after", type=float, default=2)
	ap.add_argument("--tiles", type=int, default=12)
	args = ap.parse_args(argv)
	if args.cut:
		cut(args.cut, args.before, args.after, args.tiles)
		return 0
	if not args.name:
		ap.error("--name")
	folder = os.path.join(tk.ROOT, "data", "previews", "action_" + args.name)
	if os.path.exists(os.path.join(folder, "times.txt")):
		ap.error("%s is a film already: another --name, or delete it" % folder)
	os.makedirs(folder, exist_ok=True)
	code = film(args, folder)
	if code:
		return code
	finish(folder, None if args.crop == "none" else tuple(int(v) for v in args.crop.split(",")))
	cut(folder, args.before, args.after, args.tiles)
	return 0


if __name__ == "__main__":
	sys.exit(main(sys.argv[1:]))
