/* SPDX-License-Identifier: GPL-3.0-or-later */
#ifndef VION_MPV_BRIDGE_H
#define VION_MPV_BRIDGE_H
#include <stdint.h>
typedef struct VIONMPV VIONMPV;
VIONMPV *vion_mpv_create(const char *decoder,int hardware_only);
int vion_mpv_renderer(VIONMPV *p);
int vion_mpv_render(VIONMPV *p,int width,int height,int force);
void vion_mpv_release_renderer(VIONMPV *p);
int vion_mpv_load(VIONMPV *p,const char *url,const char *agent,const char *referer,const char *origin);
/* Synchronous playlist manipulation only; actual network opening remains asynchronous.
 * Returns current replacement entry ID, allowing stale start/end events to be rejected. */
int vion_mpv_load_entry(VIONMPV *p,const char *url,const char *agent,const char *referer,const char *origin,int64_t *entry_id);
int vion_mpv_set(VIONMPV *p,const char *name,const char *value);
int vion_mpv_command(VIONMPV *p,const char *a,const char *b,const char *c);
int vion_mpv_add_subtitle(VIONMPV *p,const char *path);
char *vion_mpv_property(VIONMPV *p,const char *name);
void vion_mpv_free_string(char *s);
/* returns mpv event ID; reason/error are filled for end-file; status for known HTTP errors */
int vion_mpv_event(VIONMPV *p,int *reason,int *error,int *http_status);
/* Also exposes entry IDs for start/end and redirect's inserted entry range. */
int vion_mpv_event_entry(VIONMPV *p,int *reason,int *error,int *http_status,int64_t *entry_id,int64_t *insert_id,int *insert_count);
void vion_mpv_destroy(VIONMPV *p);
#endif
