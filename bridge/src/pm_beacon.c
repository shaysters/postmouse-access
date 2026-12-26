/*
 * Beacon sound for the guided path: short tone pulses, panned left/right
 * by direction, pitched by height, repeating faster as you get closer.
 * Sounds behind you are lower and duller so front and back differ.
 *
 * Driven by pipe commands (see pm_speech.c):
 *   P<pan>,<pitch>,<interval_ms>,<volume>,<behind>   set beacon
 *     pan -1..1 (left..right), pitch multiplier (1 = normal),
 *     interval between pulses in ms, volume 0..1, behind 0 or 1
 *   Q                                               silence the beacon
 *   T<freq>,<ms>,<volume>                           one-off tone (cues)
 */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <mmsystem.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define RATE 44100
#define BUF_FRAMES 1024
#define NBUF 4

typedef struct {
  volatile LONG on;
  volatile float pan, pitch, volume;
  volatile int interval_ms, behind;
} BeaconParams;

static BeaconParams g_b = {0, 0.f, 1.f, 0.5f, 600, 0};
static CRITICAL_SECTION g_blk;
static volatile LONG g_started;

/* one-off tones */
static volatile float g_tone_freq, g_tone_vol;
static volatile LONG g_tone_left;

static void gen(short *out, int frames) {
  static double phase, tphase;
  static int since_pulse = 1 << 30;
  static int pulse_pos = -1;
  static float lp; /* low-pass state for "behind" */
  EnterCriticalSection(&g_blk);
  BeaconParams b = g_b;
  LeaveCriticalSection(&g_blk);
  const int pulse_len = RATE * 70 / 1000;
  for (int i = 0; i < frames; i++) {
    float s = 0.f;
    if (b.on) {
      int interval = (int)((long long)RATE * b.interval_ms / 1000);
      if (since_pulse >= interval) { since_pulse = 0; pulse_pos = 0; }
      since_pulse++;
      if (pulse_pos >= 0 && pulse_pos < pulse_len) {
        float t = (float)pulse_pos / pulse_len;
        float env = t < 0.1f ? t / 0.1f : (1.f - t) / 0.9f; /* quick attack, fade out */
        double f = (b.behind ? 330.0 : 660.0) * b.pitch;
        phase += 2.0 * 3.14159265358979 * f / RATE;
        /* a little second harmonic in front makes it brighter than behind */
        float v = (float)sin(phase) + (b.behind ? 0.f : 0.35f * (float)sin(2 * phase));
        s = v * env * b.volume;
        pulse_pos++;
      } else {
        pulse_pos = -1;
      }
      if (b.behind) { lp += 0.25f * (s - lp); s = lp; }
    }
    float tone = 0.f;
    if (g_tone_left > 0) {
      tphase += 2.0 * 3.14159265358979 * g_tone_freq / RATE;
      tone = (float)sin(tphase) * g_tone_vol * (g_tone_left < 600 ? g_tone_left / 600.f : 1.f);
      InterlockedDecrement(&g_tone_left);
    }
    /* equal-power pan for the beacon; cue tones stay centred */
    float pan = b.pan < -1 ? -1 : b.pan > 1 ? 1 : b.pan;
    float a = (pan + 1.f) * 0.7853982f;
    float l = s * cosf(a) + tone * 0.7f, r = s * sinf(a) + tone * 0.7f;
    l = l > 1 ? 1 : l < -1 ? -1 : l;
    r = r > 1 ? 1 : r < -1 ? -1 : r;
    out[2 * i] = (short)(l * 28000);
    out[2 * i + 1] = (short)(r * 28000);
  }
}

static DWORD WINAPI audio_thread(LPVOID unused) {
  (void)unused;
  HANDLE ev = CreateEventW(NULL, FALSE, FALSE, NULL);
  WAVEFORMATEX wf = {WAVE_FORMAT_PCM, 2, RATE, RATE * 4, 4, 16, 0};
  HWAVEOUT wo;
  if (waveOutOpen(&wo, WAVE_MAPPER, &wf, (DWORD_PTR)ev, 0, CALLBACK_EVENT) != MMSYSERR_NOERROR) return 1;
  static short bufs[NBUF][BUF_FRAMES * 2];
  WAVEHDR hdr[NBUF];
  for (int i = 0; i < NBUF; i++) {
    memset(&hdr[i], 0, sizeof hdr[i]);
    hdr[i].lpData = (LPSTR)bufs[i];
    hdr[i].dwBufferLength = sizeof bufs[i];
    gen(bufs[i], BUF_FRAMES);
    waveOutPrepareHeader(wo, &hdr[i], sizeof hdr[i]);
    waveOutWrite(wo, &hdr[i], sizeof hdr[i]);
  }
  for (;;) {
    WaitForSingleObject(ev, 100);
    for (int i = 0; i < NBUF; i++) {
      if (hdr[i].dwFlags & WHDR_DONE) {
        gen(bufs[i], BUF_FRAMES);
        hdr[i].dwFlags &= ~WHDR_DONE;
        waveOutWrite(wo, &hdr[i], sizeof hdr[i]);
      }
    }
  }
  return 0;
}

static void ensure_started(void) {
  if (InterlockedCompareExchange(&g_started, 1, 0) == 0) {
    InitializeCriticalSection(&g_blk);
    HANDLE t = CreateThread(NULL, 0, audio_thread, NULL, 0, NULL);
    if (t) { SetThreadPriority(t, THREAD_PRIORITY_ABOVE_NORMAL); CloseHandle(t); }
  }
}

void pm_beacon_command(const char *line) {
  ensure_started();
  if (line[0] == 'P') {
    float pan = 0, pitch = 1, vol = 0.5f;
    int interval = 600, behind = 0;
    sscanf(line + 1, "%f,%f,%d,%f,%d", &pan, &pitch, &interval, &vol, &behind);
    if (interval < 60) interval = 60;
    EnterCriticalSection(&g_blk);
    g_b.pan = pan; g_b.pitch = pitch; g_b.interval_ms = interval; g_b.volume = vol; g_b.behind = behind;
    g_b.on = 1;
    LeaveCriticalSection(&g_blk);
  } else if (line[0] == 'Q') {
    EnterCriticalSection(&g_blk);
    g_b.on = 0;
    LeaveCriticalSection(&g_blk);
  } else if (line[0] == 'T') {
    float f = 880, v = 0.4f; int ms = 120;
    sscanf(line + 1, "%f,%d,%f", &f, &ms, &v);
    g_tone_freq = f; g_tone_vol = v;
    InterlockedExchange(&g_tone_left, RATE * ms / 1000);
  }
}
