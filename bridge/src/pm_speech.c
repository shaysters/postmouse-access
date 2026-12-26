/*
 * Postmouse Access speech bridge.
 *
 * Loads prism.dll from the folder this DLL lives in and exposes a few
 * plain C functions. The Lua binding (pm_lua.c) calls these.
 * Prism is resolved at runtime so a missing prism.dll never stops the game.
 */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#include "pm_speech.h"

typedef struct PrismConfigRaw {
  uint8_t bytes[128]; /* larger than PrismConfig; prism_config_init fills it */
} PrismConfigRaw;

typedef PrismConfigRaw (__cdecl *fn_config_init)(void);
typedef void *(__cdecl *fn_init)(PrismConfigRaw *cfg);
typedef void *(__cdecl *fn_acquire_best)(void *ctx);
typedef int (__cdecl *fn_backend_init)(void *backend);
typedef const char *(__cdecl *fn_backend_name)(void *backend);
typedef int (__cdecl *fn_output)(void *backend, const char *text, bool interrupt);
typedef int (__cdecl *fn_speak)(void *backend, const char *text, bool interrupt);
typedef int (__cdecl *fn_braille)(void *backend, const char *text);
typedef int (__cdecl *fn_stop)(void *backend);

static HMODULE g_prism;
static void *g_ctx;
static void *g_backend;
static fn_output p_output;
static fn_speak p_speak;
static fn_braille p_braille;
static fn_stop p_stop;
static char g_backend_name[64] = "none";
static char g_error[256] = "";
static CRITICAL_SECTION g_lock;
static volatile LONG g_lock_ready;

static void lock_init(void) {
  if (InterlockedCompareExchange(&g_lock_ready, 1, 0) == 0)
    InitializeCriticalSection(&g_lock);
}

static void own_folder(wchar_t *out, DWORD size) {
  HMODULE self = NULL;
  GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS |
                         GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                     (LPCWSTR)&own_folder, &self);
  DWORD n = GetModuleFileNameW(self, out, size);
  while (n > 0 && out[n - 1] != L'\\' && out[n - 1] != L'/') n--;
  out[n] = 0;
}

PM_API int pm_init(void) {
  lock_init();
  EnterCriticalSection(&g_lock);
  if (g_backend) { LeaveCriticalSection(&g_lock); return 1; }

  wchar_t path[MAX_PATH];
  own_folder(path, MAX_PATH);
  wcsncat(path, L"prism.dll", MAX_PATH - wcslen(path) - 1);
  g_prism = LoadLibraryExW(path, NULL, LOAD_WITH_ALTERED_SEARCH_PATH);
  if (!g_prism) {
    snprintf(g_error, sizeof g_error, "prism.dll not found next to bridge (error %lu)", GetLastError());
    LeaveCriticalSection(&g_lock);
    return 0;
  }

  fn_config_init p_config_init = (fn_config_init)GetProcAddress(g_prism, "prism_config_init");
  fn_init p_init = (fn_init)GetProcAddress(g_prism, "prism_init");
  fn_acquire_best p_best = (fn_acquire_best)GetProcAddress(g_prism, "prism_registry_acquire_best");
  fn_backend_init p_binit = (fn_backend_init)GetProcAddress(g_prism, "prism_backend_initialize");
  fn_backend_name p_bname = (fn_backend_name)GetProcAddress(g_prism, "prism_backend_name");
  p_output = (fn_output)GetProcAddress(g_prism, "prism_backend_output");
  p_speak = (fn_speak)GetProcAddress(g_prism, "prism_backend_speak");
  p_braille = (fn_braille)GetProcAddress(g_prism, "prism_backend_braille");
  p_stop = (fn_stop)GetProcAddress(g_prism, "prism_backend_stop");
  if (!p_config_init || !p_init || !p_best || !p_binit || !p_speak) {
    snprintf(g_error, sizeof g_error, "prism.dll is missing expected functions");
    LeaveCriticalSection(&g_lock);
    return 0;
  }

  static PrismConfigRaw cfg;
  cfg = p_config_init();
  g_ctx = p_init(&cfg);
  if (!g_ctx) {
    snprintf(g_error, sizeof g_error, "prism_init failed");
    LeaveCriticalSection(&g_lock);
    return 0;
  }
  void *backend = p_best(g_ctx);
  if (!backend) {
    snprintf(g_error, sizeof g_error, "no speech backend available");
    LeaveCriticalSection(&g_lock);
    return 0;
  }
  int err = p_binit(backend);
  if (err != 0 && err != 15 /* already initialized */) {
    snprintf(g_error, sizeof g_error, "backend initialize returned %d", err);
    LeaveCriticalSection(&g_lock);
    return 0;
  }
  g_backend = backend;
  if (p_bname) {
    const char *n = p_bname(backend);
    if (n) snprintf(g_backend_name, sizeof g_backend_name, "%s", n);
  }
  LeaveCriticalSection(&g_lock);
  return 1;
}

PM_API int pm_speak(const char *utf8, int interrupt) {
  if (!utf8 || !*utf8) return 0;
  if (!g_backend && !pm_init()) return 0;
  EnterCriticalSection(&g_lock);
  int err = -1;
  if (p_output) err = p_output(g_backend, utf8, interrupt != 0);
  if (err != 0) {
    /* backend without combined output: speak, then braille best-effort */
    err = p_speak(g_backend, utf8, interrupt != 0);
    if (p_braille) p_braille(g_backend, utf8);
  }
  LeaveCriticalSection(&g_lock);
  return err == 0;
}

PM_API int pm_braille(const char *utf8) {
  if (!utf8 || !p_braille || (!g_backend && !pm_init())) return 0;
  EnterCriticalSection(&g_lock);
  int err = p_braille(g_backend, utf8);
  LeaveCriticalSection(&g_lock);
  return err == 0;
}

PM_API int pm_stop(void) {
  if (!g_backend || !p_stop) return 0;
  EnterCriticalSection(&g_lock);
  int err = p_stop(g_backend);
  LeaveCriticalSection(&g_lock);
  return err == 0;
}

PM_API const char *pm_backend_name(void) { return g_backend_name; }
PM_API const char *pm_last_error(void) { return g_error; }

/*
 * Pipe server for the UE4SS Lua mod.
 *
 * UE4SS does not export the Lua C API, so the mod cannot call C functions
 * directly. Instead it loads this DLL with package.loadlib(path, "*"), which
 * runs DllMain and starts this thread, then opens \\.\pipe\PostmouseAccess
 * with io.open and writes one command per line:
 *   S<text>   speak, queued after current speech
 *   I<text>   speak, interrupting current speech
 *   B<text>   braille only
 *   X         stop speech
 *   P/Q/T     beacon and cue tones, see pm_beacon.c
 *   K<steps>  keys for auto-walk, see pm_keys.c
 * Text is UTF-8. A new line ends a command; the mod turns line breaks in
 * text into spaces before sending.
 */
#define PIPE_NAME L"\\\\.\\pipe\\PostmouseAccess"
#define LINE_MAX_BYTES 8192

void pm_beacon_command(const char *line);
void pm_native_command(const char *line);
void pm_keys_command(const char *line);

static void run_command(char *line) {
  size_t n = strlen(line);
  while (n > 0 && (line[n - 1] == '\r' || line[n - 1] == '\n')) line[--n] = 0;
  if (n == 0) return;
  switch (line[0]) {
    case 'S': pm_speak(line + 1, 0); break;
    case 'I': pm_speak(line + 1, 1); break;
    case 'B': pm_braille(line + 1); break;
    case 'X': pm_stop(); break;
    case 'P': case 'Q': case 'T': pm_beacon_command(line); break;
    case 'D': case 'N': case 'G': case 'L': pm_native_command(line); break;
    case 'K': pm_keys_command(line); break;
    default: break;
  }
}

static DWORD WINAPI pipe_thread(LPVOID unused) {
  (void)unused;
  static char buf[LINE_MAX_BYTES];
  static char line[LINE_MAX_BYTES];
  pm_init();
  for (;;) {
    HANDLE pipe = CreateNamedPipeW(PIPE_NAME, PIPE_ACCESS_INBOUND,
                                   PIPE_TYPE_BYTE | PIPE_READMODE_BYTE | PIPE_WAIT,
                                   1, 0, LINE_MAX_BYTES, 0, NULL);
    if (pipe == INVALID_HANDLE_VALUE) { Sleep(1000); continue; }
    BOOL connected = ConnectNamedPipe(pipe, NULL) ? TRUE : (GetLastError() == ERROR_PIPE_CONNECTED);
    size_t used = 0;
    while (connected) {
      DWORD got = 0;
      if (!ReadFile(pipe, buf, sizeof buf, &got, NULL) || got == 0) break;
      for (DWORD i = 0; i < got; i++) {
        char c = buf[i];
        if (c == '\n') {
          line[used] = 0;
          run_command(line);
          used = 0;
        } else if (used < sizeof line - 1) {
          line[used++] = c;
        }
      }
    }
    if (used > 0) { line[used] = 0; run_command(line); }
    DisconnectNamedPipe(pipe);
    CloseHandle(pipe);
  }
  return 0;
}

BOOL WINAPI DllMain(HINSTANCE inst, DWORD reason, LPVOID reserved) {
  (void)reserved;
  if (reason == DLL_PROCESS_ATTACH) {
    DisableThreadLibraryCalls(inst);
    lock_init();
    /* Only start the pipe when loaded by the game, not by the test tool. */
    if (!GetEnvironmentVariableW(L"PM_SPEECH_NO_PIPE", NULL, 0)) {
      HANDLE t = CreateThread(NULL, 0, pipe_thread, NULL, 0, NULL);
      if (t) CloseHandle(t);
    }
  }
  return TRUE;
}
