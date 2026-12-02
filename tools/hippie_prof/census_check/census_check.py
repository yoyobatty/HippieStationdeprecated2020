"""Checks hippie_prof.dll's census and refs exports (BYOND's own object tables, read natively) in real dd.exe worlds: PASS or FAIL
for each part, and how long they took.

Builds hippie_prof.dll from tools/hippie_prof/hippie_prof.c into data/census_check/, compiles census_check.dme there and runs it:
  - the census's count of each test type against DM's own count (for(var/datum/D) and friends)
  - refs on one target held every way there is: a datum's, an obj's, a mob's, an area's and an image's var, a global var, an element of a global list,
    an association's value and key (lists held by a datum's var), and lists that only proc frames hold (a sleeping proc's local):
    each found once, with what holds the list
  - then again with 300,000 more datums, for the time each takes at the size of a real round
Takes about a minute. Needs Visual Studio's x86 C tools, like tools/hippie_prof/build.bat. Waits on tools/gpu_share.py first.

    python tools/hippie_prof/census_check/census_check.py
"""
import os
import shutil
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
WORK = os.path.join(REPO, "data", "census_check")
BYOND = r"C:\Program Files (x86)\BYOND\bin"
VS = [rf"C:\Program Files\Microsoft Visual Studio\2022\{e}\VC\Auxiliary\Build\vcvarsall.bat" for e in ("Community", "Professional", "Enterprise", "BuildTools")]


def cl(args):
	vcvars = os.environ.get("VCVARSALL") or next((p for p in VS if os.path.exists(p)), None)
	if not vcvars:
		sys.exit("Visual Studio 2022 with the C++ tools wasn't found: set VCVARSALL")
	r = subprocess.run(f'"{vcvars}" x64_x86 >nul 2>&1 && cl /nologo {args}', shell=True, cwd=WORK, capture_output=True, text=True)
	if r.returncode:
		sys.exit("cl failed:\n" + r.stdout + r.stderr)


def run(fillers):
	out = os.path.join(WORK, "out.txt")
	if os.path.exists(out):
		os.remove(out)
	params = f"prof={WORK}\\prof_census.dll&fillers={fillers}"
	proc = subprocess.Popen([os.path.join(BYOND, "dd.exe"), "census_check.dmb", "0", "-trusted", "-invisible", "-params", params],
		cwd=WORK, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
	try:
		proc.wait(timeout=180)
	except subprocess.TimeoutExpired:
		subprocess.run(["taskkill", "/F", "/PID", str(proc.pid)], capture_output=True)
	return open(out, encoding="utf-8", errors="replace").read().splitlines() if os.path.exists(out) else []


def main():
	if os.path.exists(WORK):
		shutil.rmtree(WORK)
	os.makedirs(WORK)
	shutil.copy(os.path.join(HERE, "census_check.dme"), WORK)
	src = os.path.join(REPO, "tools", "hippie_prof", "hippie_prof.c")
	cl(f'/O2 /MT /LD /W3 /D_CRT_SECURE_NO_WARNINGS "{src}" /Fo:prof_census.obj /Fe:prof_census.dll')
	subprocess.run([sys.executable, os.path.join(REPO, "tools", "gpu_share.py"), "wait", "census_check"], cwd=REPO)
	env = dict(os.environ)
	env.pop("__COMPAT_LAYER", None)
	r = subprocess.run([os.path.join(BYOND, "dm.exe"), "census_check.dme"], cwd=WORK, capture_output=True, text=True, env=env)
	if "0 errors" not in r.stdout:
		sys.exit("dm.exe failed:\n" + r.stdout)
	started = time.time()
	results = []
	for fillers in (0, 300000):
		lines = run(fillers)
		if not lines or lines[-1] != "done":
			print(f"FAIL  the world with {fillers} more datums didn't finish: {lines[-3:] if lines else 'no output'}")
			results.append(False)
			continue
		for line in lines:
			name, expected, got = (line.split("|") + ["", ""])[:3]
			if name.endswith(" ms"):
				print(f"      {name} with {fillers} more datums: {got}")
			elif name == "hit":
				if fillers == 0:
					print(f"      hit: {expected} x{got}")
			elif name != "done":
				ok = expected == got
				results.append(ok)
				print(f"{'PASS' if ok else 'FAIL'}  {name} ({fillers} more datums): expected {expected}, got {got or 'nothing'}")
	print(f"{sum(results)}/{len(results)} passed in {time.time() - started:.0f} s; files in {WORK}")
	sys.exit(0 if results and all(results) else 1)


if __name__ == "__main__":
	main()
