/* SPDX-License-Identifier: GPL-3.0-or-later
 * Uses SQLite's public C ABI, loaded from the system. No embedded database engine. */
#include "VIONLegacySQLite.h"
#include <dlfcn.h>
#include <stdlib.h>
#include <string.h>
typedef struct sqlite3 sqlite3;
struct VIONLegacyDB {
    void *lib; sqlite3 *db;
    int (*open)(const char *, sqlite3 **, int, const char *);
    int (*exec)(sqlite3 *, const char *, vion_row_callback, void *, char **);
    int (*close)(sqlite3 *);
    int (*timeout)(sqlite3 *, int);
};
VIONLegacyDB *vion_legacy_open(const char *path) {
    VIONLegacyDB *d=calloc(1,sizeof(*d)); if(!d)return NULL;
#ifdef __APPLE__
    d->lib=dlopen("/usr/lib/libsqlite3.dylib",RTLD_LOCAL|RTLD_NOW);
#else
    d->lib=dlopen("libsqlite3.so.0",RTLD_LOCAL|RTLD_NOW);
#endif
    if(!d->lib)goto failed;
    d->open=dlsym(d->lib,"sqlite3_open_v2");d->exec=dlsym(d->lib,"sqlite3_exec");d->close=dlsym(d->lib,"sqlite3_close");d->timeout=dlsym(d->lib,"sqlite3_busy_timeout");
    if(!d->open||!d->exec||!d->close||!d->timeout)goto failed;
    /* SQLITE_OPEN_READONLY=0x01; no URI interpretation. Existing WAL visible. */
    if(d->open(path,&d->db,1,NULL)!=0)goto failed;
    d->timeout(d->db,2000);
    if(d->exec(d->db,"PRAGMA query_only=ON; BEGIN",NULL,NULL,NULL)!=0)goto failed;
    return d;
failed: if(d->db&&d->close)d->close(d->db);if(d->lib)dlclose(d->lib);free(d);return NULL;
}
int vion_legacy_read(VIONLegacyDB *d,const char *query,vion_row_callback cb,void *ctx) {
    /* Caller uses predefined SELECTs. No arbitrary SQL from user or playlist. */
    if(!d||!query||strncmp(query,"SELECT ",7)!=0||strchr(query,';'))return -1;
    return d->exec(d->db,query,cb,ctx,NULL);
}
void vion_legacy_close(VIONLegacyDB *d) {
    if(!d)return;d->exec(d->db,"ROLLBACK",NULL,NULL,NULL);d->close(d->db);dlclose(d->lib);free(d);
}
