"""Checks hippie_prof.dll's crash black box (its blackbox export) in real dd.exe worlds, and prints PASS or FAIL for each part.

Builds a test hippie_prof (cl /DBLACKBOX_TEST, which adds the crash_test export) and threader.dll into data/blackbox_check/,
compiles blackbox_check.dme there, then runs it four times on port 0 (no network):
  unloaded  a thread wakes inside a DLL BYOND unloaded on world.Reboot(): dd.exe must crash and leave
            crashes/<time>/crash.txt naming "threader.dll+0x... (unloaded)" and the thread, plus dd.dmp
  clean     the next boot's blackbox answer must name that crash, once
  clean     and the boot after must name nothing
  fault     a fault inside hippie_prof's hook while a proc starts, on the game's thread: BYOND catches it and stops the world
            (dd.exe stays open, idle); the box must say "the world stopped" with the DM stack, and crashes/native_faults.txt
            must get a line
Takes about a minute. Needs Visual Studio's x86 C tools, like tools/hippie_prof/build.bat. Waits on tools/gpu_share.py first.

    python tools/hippie_prof/blackbox_check/blackbox_check.py
"""
import glob
import json
import os
import shutil
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
WORK = os.path.join(REPO, "data", "blackbox_check")
BYOND = r"C:\Program Files (x86)\BYOND\bin"
VS = [rf"C:\Program Files\Microsoft Visual Studio\2022\{e}\VC\Auxiliary\Build\vcvarsall.bat" for e in ("Community", "Professional", "Enterprise", "BuildTools")]


def cl(args):
	vcvars = os.environ.get("VCVARSALL") or next((p for p in VS if os.path.exists(p)), None)
	if not vcvars:
		sys.exit("Visual Studio 2022 with the C++ tools wasn't found: set VCVARSALL")
	r = subprocess.run(f'"{vcvars}" x64_x86 >nul 2>&1 && cl /nologo {args}', shell=True, cwd=WORK, capture_output=True, text=True)
	if r.returncode:
		sys.exit("cl failed:\n" + r.stdout + r.stderr)


def run(mode, wait=60):
	for name in ("out.txt",):
		if os.path.exists(os.path.join(WORK, name)):
			os.remove(os.path.join(WORK, name))
	params = f"mode={mode}&prof={WORK}\\prof_check.dll&threader={WORK}\\threader.dll"
	proc = subprocess.Popen([os.path.join(BYOND, "dd.exe"), "blackbox_check.dmb", "0", "-trusted", "-invisible", "-params", params],
		cwd=WORK, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
	try:
		code = proc.wait(timeout=wait)
	except subprocess.TimeoutExpired:
		subprocess.run(["taskkill", "/F", "/PID", str(proc.pid)], capture_output=True)
		code = None
	notes = open(os.path.join(WORK, "out.txt"), encoding="utf-8", errors="replace").read() if os.path.exists(os.path.join(WORK, "out.txt")) else ""
	answer = {}
	for line in notes.splitlines():
		if " blackbox: " in line:
			answer = json.loads(line.split(" blackbox: ", 1)[1])
	return code, notes, answer


results = []


def check(name, ok, detail=""):
	results.append(ok)
	print(f"{'PASS' if ok else 'FAIL'}  {name}{('  (' + detail + ')') if detail and not ok else ''}")


def main():
	if os.path.exists(WORK):
		shutil.rmtree(WORK)
	os.makedirs(WORK)
	shutil.copy(os.path.join(HERE, "blackbox_check.dme"), WORK)
	src = os.path.join(REPO, "tools", "hippie_prof", "hippie_prof.c")
	cl(f'/O2 /MT /LD /W3 /D_CRT_SECURE_NO_WARNINGS /DBLACKBOX_TEST "{src}" /Fo:prof_check.obj /Fe:prof_check.dll')
	cl(f'/O1 /LD "{os.path.join(HERE, "threader.c")}" /Fo:threader.obj /Fe:threader.dll')
	subprocess.run([sys.executable, os.path.join(REPO, "tools", "gpu_share.py"), "wait", "blackbox_check"], cwd=REPO)
	env = dict(os.environ)
	env.pop("__COMPAT_LAYER", None)
	r = subprocess.run([os.path.join(BYOND, "dm.exe"), "blackbox_check.dme"], cwd=WORK, capture_output=True, text=True, env=env)
	if "0 errors" not in r.stdout:
		sys.exit("dm.exe failed:\n" + r.stdout)
	started = time.time()

	code, notes, answer = run("unloaded")
	folders = [f for f in sorted(glob.glob(os.path.join(WORK, "crashes", "*"))) if os.path.isdir(f)]
	crash = open(os.path.join(folders[-1], "crash.txt"), encoding="utf-8", errors="replace").read() if folders else ""
	check("unloaded: armed with DM stacks", answer.get("armed") == 1 and answer.get("stack") == "on", str(answer))
	check("unloaded: dd.exe crashed", code not in (0, None), f"exit {code}")
	check("unloaded: crash.txt names the unloaded DLL", "threader.dll+0x" in crash and "(unloaded)" in crash, crash.splitlines()[0] if crash else "no crash.txt")
	check("unloaded: crash.txt says it wasn't the game's thread", "not the game's thread" in crash)
	check("unloaded: minidump written", bool(folders) and os.path.getsize(os.path.join(folders[-1], "dd.dmp")) > 10000 if folders and os.path.exists(os.path.join(folders[-1], "dd.dmp")) else False)

	code, notes, answer = run("clean")
	check("clean: next boot names that crash", bool(folders) and answer.get("last", "").endswith(os.path.basename(folders[-1])) and "threader.dll" in answer.get("summary", ""), str(answer))
	code, notes, answer = run("clean")
	check("clean: and only once", answer.get("last") == "", str(answer))

	code, notes, answer = run("fault", wait=15)
	faults = os.path.join(WORK, "crashes", "native_faults.txt")
	line = open(faults, encoding="utf-8", errors="replace").read().strip() if os.path.exists(faults) else ""
	folders = [f for f in sorted(glob.glob(os.path.join(WORK, "crashes", "*"))) if os.path.isdir(f)]
	box = open(os.path.join(folders[-1], "crash.txt"), encoding="utf-8", errors="replace").read() if folders else ""
	check("fault: BYOND stopped the world (no crash, no shutdown)", code is None and "still running" not in notes and "not reached" not in notes,
		f"exit {code}")
	check("fault: native_faults.txt has it with the DM stack", "prof_check.dll+0x" in line and "/proc/middle_proc < /proc/outer_proc" in line,
		line or "no native_faults.txt")
	check("fault: the box says the world stopped, with the DM stack", box.startswith("dd.exe's world stopped") and "prof_check.dll+0x" in box and
		"/proc/middle_proc" in box and "the game's thread" in box, box.splitlines()[0] if box else "no crash.txt")

	print(f"{sum(results)}/{len(results)} passed in {time.time() - started:.0f} s; files in {WORK}")
	sys.exit(0 if all(results) else 1)


if __name__ == "__main__":
	main()
