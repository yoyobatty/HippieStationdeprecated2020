#!/usr/bin/env python3
"""A strip of frames from a film_bot.py film, big enough to read: the frames between two times (seconds from the start, as in
the captions), cropped to the map pane with the caption kept, tiled into one picture.

Written to look through the boss hunt films frame by frame (2026-12-12): the contact sheet shrinks a frame to a fifth.

Usage:
  python tools/testkit/film_strip.py data/previews/film_hunt_colossus1 30 34 [--step 2] [--cols 3] [--scale 0.5] [--out strip.png]
  --crop x,y,w,h is the map in the raw window (default 10,190,1276,1010, the map pane less its black bars). A film made with
  --crop is already cropped: --crop none. The caption is kept at full size under each tile, so it can still be read.
Output: <film>/strip_<from>_<to>.png unless --out says otherwise.
"""
import argparse
import os
import sys

from PIL import Image


def frame_times(folder):
	times = {}
	path = os.path.join(folder, "times.txt")
	for line in open(path):
		bits = line.split()
		if len(bits) == 2:
			times[int(bits[0])] = int(bits[1])
	return times


def main(argv):
	ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
	ap.add_argument("film")
	ap.add_argument("start", type=float)
	ap.add_argument("end", type=float)
	ap.add_argument("--step", type=int, default=1, help="every Nth frame in the range")
	ap.add_argument("--cols", type=int, default=3)
	ap.add_argument("--scale", type=float, default=0.5)
	ap.add_argument("--crop", default="10,190,1276,1010")
	ap.add_argument("--caption", type=int, default=50, help="height of the caption film_bot.py put under each frame")
	ap.add_argument("--out")
	args = ap.parse_args(argv)
	times = frame_times(args.film)
	if not times:
		print("no times.txt in %s" % args.film)
		return 1
	t0 = min(times.values())
	picked = [n for n, ms in sorted(times.items()) if args.start <= (ms - t0) / 1000.0 <= args.end][::max(1, args.step)]
	picked = [n for n in picked if os.path.exists(os.path.join(args.film, "frame_%05d.png" % n))]
	if not picked:
		print("no frames between %g and %g s" % (args.start, args.end))
		return 1
	crop = None if args.crop == "none" else tuple(int(v) for v in args.crop.split(","))
	tiles = []
	for n in picked[:24]:
		im = Image.open(os.path.join(args.film, "frame_%05d.png" % n)).convert("RGB")
		raw_h = im.height - args.caption
		caption = im.crop((0, raw_h, im.width, im.height))
		body = im.crop((0, 0, im.width, raw_h))
		if crop:
			x, y, w, h = crop
			body = body.crop((x, y, x + w, y + h))
		body = body.resize((int(body.width * args.scale), int(body.height * args.scale)))
		tile = Image.new("RGB", (body.width, body.height + caption.height))
		tile.paste(body, (0, 0))
		tile.paste(caption.crop((0, 0, body.width, caption.height)), (0, body.height))
		tiles.append(tile)
	tw, th = tiles[0].size
	cols = min(args.cols, len(tiles))
	rows = (len(tiles) + cols - 1) // cols
	sheet = Image.new("RGB", (tw * cols, th * rows))
	for i, t in enumerate(tiles):
		sheet.paste(t, ((i % cols) * tw, (i // cols) * th))
	out = args.out or os.path.join(args.film, "strip_%g_%g.png" % (args.start, args.end))
	sheet.save(out)
	print("%d frames -> %s" % (len(tiles), out))
	return 0


if __name__ == "__main__":
	sys.exit(main(sys.argv[1:]))
