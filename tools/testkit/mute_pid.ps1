# Mutes one process's sound through Windows' own mixer (Core Audio: its audio sessions on the default output, SetMute), so a test
# DreamSeeker makes no sound whatever the game sends it. The user's rule for test games (2026-11-27): no sound unless the test is
# about sound. Used by tools/testkit/film_bot.py; usable on any process:  powershell -File mute_pid.ps1 <pid> [-Unmute]
# Prints "muted N session(s)" (0 when the process has opened no sound yet: call it again once it has).
param([int]$ProcessId, [switch]$Unmute)

Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;

[Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMMDeviceEnumerator {
	int NotImpl1();
	int GetDefaultAudioEndpoint(int dataFlow, int role, out IMMDevice device);
}
[Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMMDevice {
	int Activate(ref Guid iid, int clsCtx, IntPtr activationParams, [MarshalAs(UnmanagedType.IUnknown)] out object iface);
}
[Guid("77AA99A0-1BD6-484F-8BC7-2C654C9A9B6F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAudioSessionManager2 {
	int NotImpl1();
	int NotImpl2();
	int GetSessionEnumerator(out IAudioSessionEnumerator sessionEnum);
}
[Guid("E2F5BB11-0570-40CA-ACDD-3AA01277DEE8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAudioSessionEnumerator {
	int GetCount(out int count);
	int GetSession(int index, out IAudioSessionControl2 session);
}
[Guid("bfb7ff88-7239-4fc9-8fa2-07c950be9c6d"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAudioSessionControl2 {
	int NotImpl0(); int NotImpl1(); int NotImpl2(); int NotImpl3(); int NotImpl4(); int NotImpl5(); int NotImpl6(); int NotImpl7(); int NotImpl8();
	int GetSessionIdentifier([MarshalAs(UnmanagedType.LPWStr)] out string id);
	int GetSessionInstanceIdentifier([MarshalAs(UnmanagedType.LPWStr)] out string id);
	int GetProcessId(out int pid);
}
[Guid("87CE5498-68D6-44E5-9215-6DA47EF883D8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface ISimpleAudioVolume {
	int SetMasterVolume(float level, ref Guid eventContext);
	int GetMasterVolume(out float level);
	int SetMute(bool mute, ref Guid eventContext);
	int GetMute(out bool mute);
}
[ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")]
class MMDeviceEnumeratorCom {}

public static class TkMute {
	public static int Set(int pid, bool mute) {
		var enumerator = (IMMDeviceEnumerator)(new MMDeviceEnumeratorCom());
		IMMDevice device;
		enumerator.GetDefaultAudioEndpoint(0, 1, out device);
		Guid iid = typeof(IAudioSessionManager2).GUID;
		object o;
		device.Activate(ref iid, 23, IntPtr.Zero, out o);
		var manager = (IAudioSessionManager2)o;
		IAudioSessionEnumerator sessions;
		manager.GetSessionEnumerator(out sessions);
		int count, done = 0;
		sessions.GetCount(out count);
		Guid none = Guid.Empty;
		for (int i = 0; i < count; i++) {
			IAudioSessionControl2 s;
			sessions.GetSession(i, out s);
			int spid;
			s.GetProcessId(out spid);
			if (spid != pid) continue;
			var vol = (ISimpleAudioVolume)s;
			vol.SetMute(mute, ref none);
			done++;
		}
		return done;
	}
}
"@

$n = [TkMute]::Set($ProcessId, -not $Unmute)
Write-Output ("{0} {1} session(s)" -f ($(if ($Unmute) { "unmuted" } else { "muted" })), $n)
