/*
 * Native line traces for the area survey.
 *
 * Calling KismetSystemLibrary::LineTraceSingle from UE4SS Lua leaks ~3 KB per
 * call, which crashes the game after ~100k traces. So the survey calls it
 * here instead, through UObject::ProcessEvent (a virtual, found in the
 * object's vtable). The Lua side passes the object and function addresses and
 * then blocks on the reply pipe, so the game thread is paused while we work.
 *
 * Commands (pipe, see pm_speech.c):
 *   D<cdo>,<func>,<ctx>,<pe>,<x>,<y>,<top>,<bottom>        one trace, reply = hex of the param block
 *   N<cdo>,<func>,<ctx>,<pe>,<minX>,<minY>,<cell>,<nx>,<row0>,<rows>,<top>,<bottom>,<path>
 *        survey rows into a .pmap file (appends rows; header written by Lua)
 * Replies go to \\.\pipe\PostmouseAccessReply as one line.
 */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef void (*ProcessEventFn)(void *self, void *fn, void *parms);

/* LineTraceSingle parameter block layout (UE 4.26), read from the engine with the L command:
 * ctx 0, Start 8, End 14, TraceChannel 20, bTraceComplex 21, ActorsToIgnore 28, DrawDebugType 38,
 * OutHit 3C (8C bytes), bIgnoreSelf C8, TraceColor CC, TraceHitColor DC, DrawTime EC, ReturnValue F0. */
static const int OFF_CTX = 0x00, OFF_START = 0x08, OFF_END = 0x14, OFF_CHANNEL = 0x20, OFF_COMPLEX = 0x21,
                 OFF_DEBUG = 0x38, OFF_HIT = 0x3C, OFF_SELF = 0xC8, OFF_RET = 0xF0, PARM_SIZE = 0x100;
/* FHitResult: Time 8, ImpactPoint 1C, ImpactNormal 34, PhysMaterial (weak ptr) 64. */
static const int HR_TIME = 0x08, HR_IMPACT = 0x1C, HR_NORMAL = 0x34, HR_PHYS = 0x64;

/* When running a job from pm_job (game thread), replies go to job_out.txt. */
static FILE *g_reply_file;

static void reply(const char *text) {
  if (g_reply_file) { fputs(text, g_reply_file); fputc(10, g_reply_file); return; }
  HANDLE p = CreateNamedPipeW(L"\\\\.\\pipe\\PostmouseAccessReply", PIPE_ACCESS_OUTBOUND,
                              PIPE_TYPE_BYTE | PIPE_WAIT, 1, 65536, 0, 0, NULL);
  if (p == INVALID_HANDLE_VALUE) return;
  /* Wait up to 10 s for the mod to open it. */
  OVERLAPPED ov = {0};
  BOOL ok = ConnectNamedPipe(p, NULL) ? TRUE : (GetLastError() == ERROR_PIPE_CONNECTED);
  if (ok) {
    DWORD w;
    WriteFile(p, text, (DWORD)strlen(text), &w, NULL);
    WriteFile(p, "\n", 1, &w, NULL);
    FlushFileBuffers(p);
  }
  (void)ov;
  DisconnectNamedPipe(p);
  CloseHandle(p);
}

static int call_direct(void *obj, unsigned char *fn, unsigned char *parms);
struct TracerS;

typedef struct {
  void *cdo, *fn, *ctx;
  ProcessEventFn pe;
} Tracer;

static int tracer_from(Tracer *t, unsigned long long cdo, unsigned long long fn, unsigned long long ctx, int peIndex) {
  t->cdo = (void *)(uintptr_t)cdo;
  t->fn = (void *)(uintptr_t)fn;
  t->ctx = (void *)(uintptr_t)ctx;
  if (!t->cdo || !t->fn || !t->ctx) return 0;
  void **vtable = *(void ***)t->cdo;
  t->pe = (ProcessEventFn)vtable[peIndex];
  return t->pe != NULL;
}

/* One downward trace. Returns 1 on hit. */
static int trace(Tracer *t, unsigned char *parms, float x, float y, float top, float bottom) {
  memset(parms, 0, PARM_SIZE);
  *(void **)(parms + OFF_CTX) = t->ctx;
  float *s = (float *)(parms + OFF_START), *e = (float *)(parms + OFF_END);
  s[0] = x; s[1] = y; s[2] = top;
  e[0] = x; e[1] = y; e[2] = bottom;
  parms[OFF_CHANNEL] = 0;  /* Visibility */
  parms[OFF_COMPLEX] = 0;  /* simple collision */
  parms[OFF_DEBUG] = 0;
  parms[OFF_SELF] = 1;
  call_direct(t->cdo, (unsigned char *)t->fn, parms);
  return parms[OFF_RET] != 0;
}

/* Any trace from a to b. Returns 1 on hit. */
static int trace_ab(Tracer *t, unsigned char *parms, const float *a, const float *b) {
  memset(parms, 0, PARM_SIZE);
  *(void **)(parms + OFF_CTX) = t->ctx;
  memcpy(parms + OFF_START, a, 12);
  memcpy(parms + OFF_END, b, 12);
  parms[OFF_SELF] = 1;
  call_direct(t->cdo, (unsigned char *)t->fn, parms);
  return parms[OFF_RET] != 0;
}

/* S<tracer>;x1,y1,z1,x2,y2,z2;... : reply with the indexes (0-based) of blocked segments. */
static void cmd_segments(const char *args) {
  unsigned long long cdo, fn, ctx; int pe, used = 0;
  if (sscanf(args, "%llx,%llx,%llx,%d%n", &cdo, &fn, &ctx, &pe, &used) != 4) { reply("bad args"); return; }
  Tracer t;
  if (!tracer_from(&t, cdo, fn, ctx, pe)) { reply("no tracer"); return; }
  static unsigned char parms[0x200];
  static char out[16384];
  int n = snprintf(out, sizeof out, "ok");
  const char *p = args + used;
  int idx = 0;
  while (*p == ';') {
    float a[3], b[3]; int k = 0;
    if (sscanf(p + 1, "%f,%f,%f,%f,%f,%f%n", &a[0], &a[1], &a[2], &b[0], &b[1], &b[2], &k) != 6) break;
    if (trace_ab(&t, parms, a, b) && n < (int)sizeof out - 16) n += snprintf(out + n, sizeof out - n, " %d", idx);
    p += 1 + k;
    idx++;
  }
  reply(out);
}

static void cmd_probe(const char *args) {
  unsigned long long cdo, fn, ctx; int pe; float x, y, top, bottom;
  if (sscanf(args, "%llx,%llx,%llx,%d,%f,%f,%f,%f", &cdo, &fn, &ctx, &pe, &x, &y, &top, &bottom) != 8) { reply("bad args"); return; }
  Tracer t;
  if (!tracer_from(&t, cdo, fn, ctx, pe)) { reply("no tracer"); return; }
  static unsigned char parms[0x200];
  int hit = trace(&t, parms, x, y, top, bottom);
  char out[0x200 * 3 + 64];
  int n = snprintf(out, sizeof out, "hit=%d ", hit);
  for (int i = 0; i < PARM_SIZE; i += 4) n += snprintf(out + n, sizeof out - n, "%02x:%08x ", i, *(unsigned *)(parms + i));
  reply(out);
}

/* Sphere sweep (KismetSystemLibrary::SphereTraceSingle): same layout as the line
 * trace plus Radius at 0x20, TraceChannel 0x24, bTraceComplex 0x25. Unlike a ray,
 * a sweep that starts inside a solid reports it, so this finds the inside of rocks. */
static int sweep_hits(Tracer *t, void *sphereFn, unsigned char *parms, float x, float y, float z0, float z1, float r) {
  memset(parms, 0, PARM_SIZE);
  *(void **)(parms + OFF_CTX) = t->ctx;
  float *s = (float *)(parms + OFF_START), *e = (float *)(parms + OFF_END);
  s[0] = x; s[1] = y; s[2] = z0;
  e[0] = x; e[1] = y; e[2] = z1;
  *(float *)(parms + 0x20) = r;
  parms[0x24] = 0;
  parms[OFF_SELF] = 1;
  call_direct(t->cdo, (unsigned char *)sphereFn, parms);
  return parms[OFF_RET] != 0;
}

#define MAX_FLOORS 40  /* a tower with many floors above each other needs a lot more than 8 */
/* Survey rows into the .pmap file: same column format as survey.lua. */
static void cmd_survey(const char *args) {
  unsigned long long cdo, fn, ctx, sphere; int pe, cell, nx, row0, rows; float minX, minY, top, bottom;
  char path[MAX_PATH] = {0};
  int got = sscanf(args, "%llx,%llx,%llx,%d,%f,%f,%d,%d,%d,%d,%f,%f,%llx,%259[^\n]", &cdo, &fn, &ctx, &pe, &minX, &minY,
                   &cell, &nx, &row0, &rows, &top, &bottom, &sphere, path);
  if (got != 14) { reply("bad args"); return; }
  Tracer t;
  if (!tracer_from(&t, cdo, fn, ctx, pe)) { reply("no tracer"); return; }
  FILE *f = fopen(path, "ab");
  if (!f) { reply("cannot open file"); return; }
  /* Surface ids: phys material pointers, numbered in first-seen order; names are resolved in Lua. */
  static void *mats[64]; static int nmats;
  if (row0 == 0) nmats = 0;  /* new survey: surface ids start again */
  static unsigned char parms[0x200];
  long long traces = 0;
  for (int iy = row0; iy < row0 + rows; iy++) {
    for (int ix = 0; ix < nx; ix++) {
      float x = minX + ix * cell, y = minY + iy * cell;
      unsigned char col[1 + MAX_FLOORS * 5]; int nf = 0;
      float z0 = top, ceiling = 1e9f, stepIn = 40; int inside = 0;
      for (int k = 0; k < 900; k++) {
        traces++;
        if (!trace(&t, parms, x, y, z0, bottom)) break;
        unsigned char *h = parms + OFF_HIT;
        float tm = *(float *)(h + HR_TIME);
        if (tm < 0.0005f) {
          inside = 1; z0 -= stepIn;  /* small steps all the way: bigger ones skip low rooms under thick walls */
        } else {
          float z = ((float *)(h + HR_IMPACT))[2];
          float nz = ((float *)(h + HR_NORMAL))[2];
          if (inside) { ceiling = z0 + stepIn + 10; inside = 0; }  /* at most this high; measured below (10 more, so the ray up is sure to reach it) */
          stepIn = 40;
          if (nz >= 0.7f && nf < MAX_FLOORS) {
            int room = (int)((ceiling - z) / 10); if (room > 255) room = 255; if (room < 0) room = 0;
            /* Body space: a 15 cm sphere from just above step height to head height.
             * Touching anything (or starting inside a rock) means no room to stand. */
            if (room >= 11) {
              static unsigned char sp[0x200];
              traces++;
              if (sweep_hits(&t, (void *)(uintptr_t)sphere, sp, x, y, z + 60, z + 110, 15)) room = 0;
            }
            /* Inside a hollow shell (big rocks have one-sided collision): something was hit
             * above on the way down, but a ray straight up from the floor can't see its
             * underside. A real overhang (bridge, roof) has an underside the ray hits. */
            if (room >= 11 && ceiling < 1e8f) {
              static unsigned char up[0x200];
              float a[3] = { x, y, z + 5 }, b[3] = { x, y, ceiling - 5 };
              traces++;
              if (!trace_ab(&t, up, a, b)) room = 0;
              else {
                int real = (int)((((float *)(up + OFF_HIT + HR_IMPACT))[2] - z) / 10);
                if (real < room) room = real < 0 ? 0 : real;
              }
            }
            /* weak object ptr: ObjectIndex, SerialNumber */
            int matIndex = *(int *)(h + HR_PHYS);
            int sid = 0;
            void *key = (void *)(intptr_t)(matIndex + 1);
            for (int m = 0; m < nmats; m++) if (mats[m] == key) { sid = m + 1; break; }
            if (!sid && nmats < 64) { mats[nmats++] = key; sid = nmats; }
            int zi = (int)z; if (zi > 32767) zi = 32767; if (zi < -32768) zi = -32768;
            short zs = (short)zi;
            /* Walls: bit 0..3 = blocked toward +x, -x, +y, -y (knee 50 cm or chest 95 cm above the floor). */
            unsigned char walls = 0;
            if (room >= 11) {
              static const float dirs[4][2] = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } };
              for (int d = 0; d < 4; d++) {
                for (int hgt = 0; hgt < 2; hgt++) {
                  float zz = z + (hgt ? 95.f : 50.f);
                  float a[3] = { x, y, zz }, b[3] = { x + dirs[d][0] * cell, y + dirs[d][1] * cell, zz };
                  traces++;
                  if (trace_ab(&t, parms, a, b)) { walls |= (unsigned char)(1 << d); break; }
                }
              }
            }
            memcpy(col + 1 + nf * 5, &zs, 2);
            col[1 + nf * 5 + 2] = (unsigned char)room;
            col[1 + nf * 5 + 3] = (unsigned char)sid;
            col[1 + nf * 5 + 4] = walls;
            nf++;
          }
          ceiling = z; z0 = z - 20;
        }
        if (z0 <= bottom) break;
      }
      col[0] = (unsigned char)nf;
      fwrite(col, 1, 1 + nf * 5, f);
    }
  }
  fclose(f);
  char out[64 * 16 + 64];
  int n = snprintf(out, sizeof out, "ok %lld traces; mats", traces);
  for (int m = 0; m < nmats; m++) n += snprintf(out + n, sizeof out - n, " %d", (int)(intptr_t)mats[m] - 1);
  reply(out);
}

/* G<obj>,<func>,<pe>,<a>,<b>: call with two ints in the param block, reply with the block. */
static void cmd_generic(const char *args) {
  unsigned long long obj, fn; int pe, a, b;
  if (sscanf(args, "%llx,%llx,%d,%d,%d", &obj, &fn, &pe, &a, &b) != 5) { reply("bad args"); return; }
  void **vt = *(void ***)(uintptr_t)obj;
  ProcessEventFn f = (ProcessEventFn)vt[pe];
  static unsigned char parms[64];
  memset(parms, 0, sizeof parms);
  memcpy(parms, &a, 4); memcpy(parms + 4, &b, 4);
  f((void *)(uintptr_t)obj, (void *)(uintptr_t)fn, parms);
  char out[256]; int n = 0;
  for (int i = 0; i < 16; i += 4) n += snprintf(out + n, sizeof out - n, "%d ", *(int *)(parms + i));
  reply(out);
}

static int readable(const void *p, size_t n) {
  MEMORY_BASIC_INFORMATION mi;
  if (!VirtualQuery(p, &mi, sizeof mi)) return 0;
  if (mi.State != MEM_COMMIT || (mi.Protect & (PAGE_NOACCESS | PAGE_GUARD))) return 0;
  return (const char *)p + n <= (const char *)mi.BaseAddress + mi.RegionSize;
}

/* L<struct>[,<childOff>,<nextOff>,<offOff>,<sizeOff>]: list (offset,size) of a UStruct's properties. */
static void cmd_layout(const char *args) {
  unsigned long long st; int childOff = 0x50, nextOff = 0x20, offOff = 0x4C, sizeOff = 0x3C;
  if (sscanf(args, "%llx,%x,%x,%x,%x", &st, &childOff, &nextOff, &offOff, &sizeOff) < 1) { reply("bad args"); return; }
  char out[2048]; int n = 0;
  unsigned char *s = (unsigned char *)(uintptr_t)st;
  if (!readable(s + childOff, 8)) { reply("unreadable struct"); return; }
  unsigned char *f = *(unsigned char **)(s + childOff);
  for (int i = 0; i < 40 && f; i++) {
    if (!readable(f, 0x60)) { n += snprintf(out + n, sizeof out - n, "bad@%d", i); break; }
    n += snprintf(out + n, sizeof out - n, "%x/%x ", *(int *)(f + offOff), *(int *)(f + sizeOff));
    f = *(unsigned char **)(f + nextOff);
  }
  reply(out);
}

/* M<addr>,<len>: hex dump of memory. */
static void cmd_mem(const char *args) {
  unsigned long long a; int len;
  if (sscanf(args, "%llx,%x", &a, &len) != 2 || len > 0x200) { reply("bad args"); return; }
  unsigned char *p = (unsigned char *)(uintptr_t)a;
  if (!readable(p, len)) { reply("unreadable"); return; }
  char out[0x200 * 3 + 16]; int n = 0;
  for (int i = 0; i < len; i += 4) n += snprintf(out + n, sizeof out - n, "%02x:%08x ", i, *(unsigned *)(p + i));
  reply(out);
}

/*
 * Direct native call: build an FFrame (UE 4.26 layout) and call UFunction::Func.
 * ProcessEvent (vtable 68) returns values but drops out-parameters here, so
 * functions with out-params (LineTraceSingle) are called this way instead.
 */
typedef struct OutParmRec { void *Property; unsigned char *PropAddr; struct OutParmRec *Next; } OutParmRec;
typedef void (*NativeFn)(void *ctx, void *stack, void *result);
#define UF_CHILDPROPS 0x50
#define UF_RETOFF 0xB8
#define UF_FUNC 0xD8
#define FP_NEXT 0x20
#define FP_FLAGS 0x40
#define FP_OFFSET 0x4C
#define CPF_PARM 0x80ULL
#define CPF_OUTPARM 0x100ULL
#define CPF_RETURNPARM 0x400ULL

static void *g_fake_vtable[64];

static int call_direct(void *obj, unsigned char *fn, unsigned char *parms) {
  static OutParmRec outs[32];
  int nOut = 0;
  OutParmRec *head = NULL, **last = &head;
  for (unsigned char *f = *(unsigned char **)(fn + UF_CHILDPROPS); f && nOut < 32; f = *(unsigned char **)(f + FP_NEXT)) {
    unsigned long long flags = *(unsigned long long *)(f + FP_FLAGS);
    if (!(flags & CPF_PARM)) break;
    if ((flags & CPF_OUTPARM) && !(flags & CPF_RETURNPARM)) {
      OutParmRec *o = &outs[nOut++];
      o->Property = f; o->PropAddr = parms + *(int *)(f + FP_OFFSET); o->Next = NULL;
      *last = o; last = &o->Next;
    }
  }
  static unsigned char frame[0x100];
  memset(frame, 0, sizeof frame);
  *(void **)(frame + 0x00) = g_fake_vtable;                     /* FOutputDevice vtable (unused) */
  *(void **)(frame + 0x10) = fn;                                 /* Node */
  *(void **)(frame + 0x18) = obj;                                /* Object */
  *(void **)(frame + 0x20) = NULL;                               /* Code */
  *(void **)(frame + 0x28) = parms;                              /* Locals */
  *(void **)(frame + 0x78) = head;                               /* OutParms */
  *(void **)(frame + 0x80) = *(void **)(fn + UF_CHILDPROPS);     /* PropertyChainForCompiledIn */
  *(void **)(frame + 0x88) = fn;                                 /* CurrentNativeFunction */
  unsigned short retOff = *(unsigned short *)(fn + UF_RETOFF);
  void *result = retOff != 0xFFFF ? parms + retOff : NULL;
  NativeFn func = *(NativeFn *)(fn + UF_FUNC);
  if (!func) return 0;
  func(obj, frame, result);
  return 1;
}

/* F<obj>,<func>,<a>,<b>: like G but a direct native call. */
static void cmd_direct(const char *args) {
  unsigned long long obj, fn; int a, b;
  if (sscanf(args, "%llx,%llx,%d,%d", &obj, &fn, &a, &b) != 4) { reply("bad args"); return; }
  static unsigned char parms[64];
  memset(parms, 0, sizeof parms);
  memcpy(parms, &a, 4); memcpy(parms + 4, &b, 4);
  call_direct((void *)(uintptr_t)obj, (unsigned char *)(uintptr_t)fn, parms);
  char out[256]; int n = 0;
  for (int i = 0; i < 24; i += 4) n += snprintf(out + n, sizeof out - n, "%d ", *(int *)(parms + i));
  reply(out);
}

/* I<addr>: a UObject's internal index (UObjectBase::InternalIndex at 0xC). */
static void cmd_index(const char *args) {
  unsigned long long a;
  if (sscanf(args, "%llx", &a) != 1 || !readable((void *)(uintptr_t)a, 0x10)) { reply("-1"); return; }
  char out[32]; snprintf(out, sizeof out, "%d", *(int *)((unsigned char *)(uintptr_t)a + 0xC));
  reply(out);
}

/*
 * Keeps UE4SS's hooks alive. UE4SS 3.0.1 hooks game functions with small pieces
 * of code ("trampolines") that it keeps in ordinary heap memory and marks as
 * executable once, when it starts. Now and then something in the process sets
 * such a page back to plain data, and the next call through the hook crashes the
 * game (four crash reports from 2026-11-05 to 2026-12-21: access violation 8,
 * called from UE4SS.dll+0x554E19 or +0x555002). This handler sees that crash
 * coming: if, and only if, the address is what a "call [pointer]" inside
 * UE4SS.dll just called, the page is made executable again and the game goes on.
 */
static unsigned char *g_ue4ss, *g_ue4ss_end;
static volatile LONG g_repairs;

/* The pointer a call instruction (FF 15 rel32) that ends at `ret` in UE4SS.dll reads, or NULL. */
static void **called_through(unsigned char *ret) {
  if (ret < g_ue4ss + 0x1000 || ret >= g_ue4ss_end) return NULL;
  if (ret[-6] != 0xFF || ret[-5] != 0x15) return NULL;
  int rel;
  memcpy(&rel, ret - 4, 4);
  unsigned char *slot = ret + rel;
  if (slot < g_ue4ss || slot + 8 > g_ue4ss_end) return NULL;
  return (void **)slot;
}

static LONG CALLBACK on_fault(EXCEPTION_POINTERS *e) {
  EXCEPTION_RECORD *r = e->ExceptionRecord;
  if (r->ExceptionCode != EXCEPTION_ACCESS_VIOLATION || r->NumberParameters < 2 || r->ExceptionInformation[0] != 8) return EXCEPTION_CONTINUE_SEARCH;
  unsigned char *at = (unsigned char *)r->ExceptionInformation[1];
  if (!at || (DWORD64)at != e->ContextRecord->Rip) return EXCEPTION_CONTINUE_SEARCH;
  void **slot = called_through(*(unsigned char **)e->ContextRecord->Rsp);
  if (!slot || *slot != at) return EXCEPTION_CONTINUE_SEARCH;
  MEMORY_BASIC_INFORMATION mi;
  if (!VirtualQuery(at, &mi, sizeof mi) || mi.State != MEM_COMMIT || mi.Type != MEM_PRIVATE) return EXCEPTION_CONTINUE_SEARCH;
  DWORD old;
  /* (256 bytes: a trampoline can run over into the next page.) */
  if (!VirtualProtect(at, 256, PAGE_EXECUTE_READWRITE, &old) && !VirtualProtect(at, 1, PAGE_EXECUTE_READWRITE, &old)) return EXCEPTION_CONTINUE_SEARCH;
  FlushInstructionCache(GetCurrentProcess(), at, 256);
  InterlockedIncrement(&g_repairs);
  return EXCEPTION_CONTINUE_EXECUTION;
}

/* A Lua C function like pm_job; called once when the mod starts. */
__declspec(dllexport) int pm_guard(void *L) {
  (void)L;
  if (g_ue4ss) return 0;
  unsigned char *m = (unsigned char *)GetModuleHandleW(L"UE4SS.dll");
  if (!m) return 0;
  IMAGE_NT_HEADERS *nt = (IMAGE_NT_HEADERS *)(m + ((IMAGE_DOS_HEADER *)m)->e_lfanew);
  g_ue4ss_end = m + nt->OptionalHeader.SizeOfImage;
  g_ue4ss = m;
  AddVectoredExceptionHandler(1, on_fault);
  return 0;
}

/* H: how the hooks' code pages are protected, and how often one was repaired.
 * Hx: (dev, to test the repair) takes the right to execute away from them. */
static void cmd_hooks(const char *args) {
  static const int RETS[] = { 0x554E19, 0x554F22, 0x555002 };   /* UE4SS 3.0.1 */
  char out[512];
  int n = snprintf(out, sizeof out, "guard %s repairs %ld", g_ue4ss ? "on" : "off", g_repairs);
  for (int i = 0; g_ue4ss && i < 3; i++) {
    void **slot = called_through(g_ue4ss + RETS[i]);
    MEMORY_BASIC_INFORMATION mi = {0};
    if (slot && *slot) VirtualQuery(*slot, &mi, sizeof mi);
    n += snprintf(out + n, sizeof out - n, " | %p protect %lx", slot ? *slot : NULL, mi.Protect);
    DWORD old;
    if (args[0] == 'x' && slot && *slot) VirtualProtect(*slot, 1, PAGE_READWRITE, &old);
  }
  reply(out);
}

void pm_native_command(const char *line) {
  if (line[0] == 'S') { cmd_segments(line + 1); return; }
  if (line[0] == 'I') { cmd_index(line + 1); return; }
  if (line[0] == 'F') { cmd_direct(line + 1); return; }
  if (line[0] == 'M') { cmd_mem(line + 1); return; }
  if (line[0] == 'L') { cmd_layout(line + 1); return; }
  if (line[0] == 'G') cmd_generic(line + 1);
  else if (line[0] == 'D') cmd_probe(line + 1);
  else if (line[0] == 'N') cmd_survey(line + 1);
  else if (line[0] == 'H') cmd_hooks(line + 1);
}

/* Called from Lua as a C function obtained with package.loadlib(dll, "pm_job"),
 * so it runs on the game thread. It never touches the Lua state: it reads one
 * command from job.txt next to this DLL and writes the reply to job_out.txt. */
static void dll_dir(char *out, DWORD size) {
  HMODULE self = NULL;
  GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                     (LPCSTR)&dll_dir, &self);
  DWORD n = GetModuleFileNameA(self, out, size);
  while (n > 0 && out[n - 1] != 92 && out[n - 1] != '/') n--;
  out[n] = 0;
}

__declspec(dllexport) int pm_job(void *L) {
  (void)L;
  char dir[MAX_PATH], in[MAX_PATH], outp[MAX_PATH];
  dll_dir(dir, MAX_PATH);
  snprintf(in, sizeof in, "%.240sjob.txt", dir);
  snprintf(outp, sizeof outp, "%.240sjob_out.txt", dir);
  FILE *f = fopen(in, "rb");
  if (!f) return 0;
  static char line[262144];
  size_t n = fread(line, 1, sizeof line - 1, f);
  fclose(f);
  line[n] = 0;
  while (n > 0 && (line[n - 1] == 10 || line[n - 1] == 13)) line[--n] = 0;
  g_reply_file = fopen(outp, "wb");
  pm_native_command(line);
  if (g_reply_file) { fclose(g_reply_file); g_reply_file = NULL; }
  return 0;
}

/* Dev: thread probe. pm_tid (a Lua C function, like pm_job) counts calls per
 * OS thread; pm_tid_dump writes "thread count" lines to tid_out.txt next to
 * this DLL. Used to check which threads run the mod's Lua. */
static DWORD g_tids[32];
static long g_tid_counts[32];
static int g_ntids;
__declspec(dllexport) int pm_tid(void *L) {
  (void)L;
  DWORD t = GetCurrentThreadId();
  for (int i = 0; i < g_ntids; i++) if (g_tids[i] == t) { g_tid_counts[i]++; return 0; }
  if (g_ntids < 32) { g_tids[g_ntids] = t; g_tid_counts[g_ntids] = 1; g_ntids++; }
  return 0;
}
__declspec(dllexport) int pm_tid_dump(void *L) {
  (void)L;
  char dir[MAX_PATH], outp[MAX_PATH];
  dll_dir(dir, MAX_PATH);
  snprintf(outp, sizeof outp, "%.240stid_out.txt", dir);
  FILE *f = fopen(outp, "wb");
  if (!f) return 0;
  for (int i = 0; i < g_ntids; i++) fprintf(f, "%lu %ld\n", (unsigned long)g_tids[i], g_tid_counts[i]);
  fclose(f);
  return 0;
}
