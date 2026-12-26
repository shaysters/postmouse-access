#pragma once
#ifdef PM_BUILDING
#define PM_API __declspec(dllexport)
#else
#define PM_API __declspec(dllimport)
#endif

#ifdef __cplusplus
extern "C" {
#endif

PM_API int pm_init(void);
PM_API int pm_speak(const char *utf8, int interrupt);
PM_API int pm_braille(const char *utf8);
PM_API int pm_stop(void);
PM_API const char *pm_backend_name(void);
PM_API const char *pm_last_error(void);

#ifdef __cplusplus
}
#endif
