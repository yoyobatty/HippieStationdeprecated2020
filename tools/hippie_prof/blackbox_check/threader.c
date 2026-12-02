/* Test only, for blackbox_check: start_thread starts a thread that sleeps a few seconds and returns, and this DLL never pins itself.
   When BYOND unloads it (world.Reboot()) before the thread wakes, the thread returns into freed memory: the crash class the black
   box is for (rust_g 2026-11-10..14, the dashboard 2026-12-02). */
#include <windows.h>

static DWORD WINAPI sleeper(LPVOID ms) {
	Sleep((DWORD)(ULONG_PTR)ms);
	return 0;
}

__declspec(dllexport) const char *start_thread(int n, char **v) {
	(void)n; (void)v;
	HANDLE t = CreateThread(NULL, 0, sleeper, (LPVOID)(ULONG_PTR)3000, 0, NULL);
	if(!t)
		return "error";
	CloseHandle(t);
	return "ok";
}
