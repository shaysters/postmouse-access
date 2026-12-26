/*
 * Keys for auto-walk. Standing jumps, climbs and wall jumps only work as they
 * do for a player when the game sees the keys themselves, so the mod sends
 *   K<steps>   steps, split by spaces: w+ (down), w- (up), e (tap), space:80 (tap, ms), wait:200
 *   K!         forget what's still to come and let go of everything
 * and this presses them, one line after the other, in the game's own window and
 * nowhere else. Only the keys Postmouse walks with: w a s d e and space.
 */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdlib.h>
#include <string.h>

#define LINES 32
#define LINE 128
static CRITICAL_SECTION g_cs;
static HANDLE g_more;                 /* set when there's a new line, or everything is called off */
static char g_lines[LINES][LINE];
static int g_first, g_count;
static volatile LONG g_calls_off;     /* goes up with every K! */
static int g_down[256];               /* touched by the key thread only */
static HWND g_window;

static BOOL CALLBACK pick_window(HWND w, LPARAM out) {
  DWORD pid = 0;
  char cls[32] = "";
  GetWindowThreadProcessId(w, &pid);
  if (pid != GetCurrentProcessId() || !GetClassNameA(w, cls, sizeof cls) || strcmp(cls, "UnrealWindow")) return TRUE;
  *(HWND *)out = w;
  return FALSE;
}

static int key_code(const char *name) {
  if (!strcmp(name, "space")) return VK_SPACE;
  if (name[0] && !name[1] && strchr("wasde", name[0])) return name[0] - 'a' + 'A';
  return 0;
}

static void press(int vk, int down) {
  if (!g_window || !IsWindow(g_window)) { g_window = NULL; EnumWindows(pick_window, (LPARAM)&g_window); }
  if (!g_window) return;
  LPARAM l = 1 | ((LPARAM)MapVirtualKeyA(vk, MAPVK_VK_TO_VSC) << 16);
  if (!down) l |= (LPARAM)3 << 30;
  PostMessageA(g_window, down ? WM_KEYDOWN : WM_KEYUP, vk, l);
  g_down[vk] = down;
}

/* Returns 0 when everything was called off meanwhile. */
static int rest(DWORD ms, LONG round) {
  DWORD end = GetTickCount() + ms;
  while (g_calls_off == round) {
    LONG left = (LONG)(end - GetTickCount());
    if (left <= 0) return 1;
    Sleep(left < 10 ? left : 10);
  }
  return 0;
}

static void play(char *line, LONG round) {
  char *next = NULL;
  for (char *s = strtok_s(line, " ", &next); s && g_calls_off == round; s = strtok_s(NULL, " ", &next)) {
    char *ms = strchr(s, ':');
    if (ms) *ms++ = 0;
    if (!strcmp(s, "wait")) { if (!rest(ms ? atoi(ms) : 0, round)) return; continue; }
    size_t n = strlen(s);
    char last = n > 1 ? s[n - 1] : 0;
    if (last == '+' || last == '-') s[n - 1] = 0;
    int vk = key_code(s);
    if (!vk) continue;
    if (last == '+') press(vk, 1);
    else if (last == '-') press(vk, 0);
    else {
      press(vk, 1);
      int on = rest(ms ? atoi(ms) : 80, round);
      press(vk, 0);
      if (!on || !rest(50, round)) return;
    }
  }
}

static DWORD WINAPI key_thread(LPVOID unused) {
  (void)unused;
  LONG round = 0;
  for (;;) {
    WaitForSingleObject(g_more, INFINITE);
    for (;;) {
      if (round != g_calls_off) {
        round = g_calls_off;
        for (int vk = 0; vk < 256; vk++) if (g_down[vk]) press(vk, 0);
      }
      char line[LINE];
      EnterCriticalSection(&g_cs);
      int some = g_count > 0;
      if (some) { memcpy(line, g_lines[g_first], LINE); g_first = (g_first + 1) % LINES; g_count--; }
      LeaveCriticalSection(&g_cs);
      if (some) play(line, round);
      else if (round == g_calls_off) break;
    }
  }
  return 0;
}

/* Only ever called from the pipe's thread. */
void pm_keys_command(const char *line) {
  static int ready;
  if (!ready) {
    ready = 1;
    InitializeCriticalSection(&g_cs);
    g_more = CreateEventW(NULL, FALSE, FALSE, NULL);
    HANDLE t = CreateThread(NULL, 0, key_thread, NULL, 0, NULL);
    if (t) CloseHandle(t);
  }
  EnterCriticalSection(&g_cs);
  if (line[1] == '!') { g_count = 0; InterlockedIncrement(&g_calls_off); }
  else if (g_count < LINES && strlen(line + 1) < LINE) {
    strcpy(g_lines[(g_first + g_count) % LINES], line + 1);
    g_count++;
  }
  LeaveCriticalSection(&g_cs);
  SetEvent(g_more);
}
