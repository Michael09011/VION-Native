/* SPDX-License-Identifier: GPL-3.0-or-later */
#ifndef VION_LEGACY_SQLITE_H
#define VION_LEGACY_SQLITE_H
typedef struct VIONLegacyDB VIONLegacyDB;
typedef int (*vion_row_callback)(void *, int, char **, char **);
VIONLegacyDB *vion_legacy_open(const char *path);
int vion_legacy_read(VIONLegacyDB *db, const char *query, vion_row_callback callback, void *context);
void vion_legacy_close(VIONLegacyDB *db);
#endif
