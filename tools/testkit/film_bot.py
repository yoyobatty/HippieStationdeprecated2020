#!/usr/bin/env python3
"""Films one bot through a live round: a testkit server with a bot crew, a real DreamSeeker whose camera orbits the bot as a ghost follows somebody, a frame every
few seconds with what the bot is doing written under it, then an mp4 and a contact sheet to look through for anything off.

Written for the user's "film the miner for any issues" (2026-11-30). The client is muted (mute_pid.ps1) and starts minimized without
the keyboard; pictures are taken with PrintWindow, so it never needs to be on top. One DreamSeeker per machine: it refuses while the
user's game is open (client_lane.py).

Usage:
  python tools/testkit/film_bot.py --job "Shaft Miner" [--frames 120] [--every 5] [--speed 2] [--crew 25] [--map hippiestation]
                                   [--name miner] [--keep]   # --keep leaves the server and client running afterwards
  python tools/testkit/film_bot.py --bot "Jude Marlowe" ...    # a bot by name instead of by job
  python tools/testkit/film_bot.py --frames-only DIR           # just stitch frames already taken
Output: data/previews/film_<name>/ : frame_NNN.png (captioned), film.mp4 (2 frames a second), sheet.png (a grid of every
--sheet-every frame), log.jsonl (each frame's bot state: goal, step, action, area, position, health, hands).
"""
import argparse
import json
import os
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


def stamp(png, text):
	from PIL import Image, ImageDraw
	img = Image.open(png).convert("RGB")
	lines = text.split("\n")
	h = 14 * len(lines) + 8
	out = Image.new("RGB", (img.width, img.height + h), (0, 0, 0))
	out.paste(img, (0, 0))
	d = ImageDraw.Draw(out)
	for n, line in enumerate(lines):
		d.text((6, img.height + 4 + 14 * n), line, fill=(230, 230, 230))
	out.save(png)


def stitch(folder, sheet_every=6):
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
		subprocess.run([ff, "-y", "-loglevel", "error", "-framerate", "2", "-i", os.path.join(folder, "frame_%03d.png"),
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
	args = ap.parse_args(argv)
	if args.frames_only:
		print(stitch(args.frames_only, args.sheet_every))
		return 0
	if not args.job and not args.bot:
		ap.error("--job or --bot")
	name = args.name or (args.bot or args.job).lower().replace(" ", "_")
	folder = os.path.join(tk.ROOT, "data", "previews", "film_" + name)
	os.makedirs(folder, exist_ok=True)
	for f in os.listdir(folder):
		if f.startswith("frame_") or f in ("log.jsonl", "film.mp4", "sheet.png"):
			os.remove(os.path.join(folder, f))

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
					stamp(png, caption(brief, i, t0))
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
