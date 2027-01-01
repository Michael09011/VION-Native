/* SPDX-License-Identifier: GPL-3.0-or-later */
#include "VIONMPVBridge.h"
#include <mpv/client.h>
#include <mpv/render_gl.h>
#include <dlfcn.h>
#include <stdlib.h>
#include <string.h>
#include <stdio.h>
struct VIONMPV { mpv_handle *handle;mpv_render_context *render;void *gl; };
static void *glproc(void *ctx,const char *name){return dlsym(ctx,name);}
VIONMPV *vion_mpv_create(const char *decoder,int hardware_only){
    VIONMPV *p=calloc(1,sizeof(*p));if(!p)return NULL;
    p->handle=mpv_create();if(!p->handle){free(p);return NULL;}
    const char *options[][2]={{"config","no"},{"load-scripts","no"},{"autoload-files","no"},{"ytdl","no"},{"vo","libmpv"},{"hwdec",decoder},{"tls-verify","yes"},{"network-timeout","10"},{"terminal","no"},{"cache","yes"},{"demuxer-max-bytes","33554432"},{"demuxer-max-back-bytes","8388608"},{"cache-secs","10"},{"audio-display","no"}};
    for(unsigned i=0;i<sizeof(options)/sizeof(options[0]);i++) if(mpv_set_option_string(p->handle,options[i][0],options[i][1])<0){vion_mpv_destroy(p);return NULL;}
    if(hardware_only && mpv_set_option_string(p->handle,"hwdec-software-fallback","no")<0){vion_mpv_destroy(p);return NULL;}
    if(mpv_initialize(p->handle)<0){vion_mpv_destroy(p);return NULL;}
    mpv_request_log_messages(p->handle,"warn");return p;
}
int vion_mpv_renderer(VIONMPV *p){
    if(!p)return -1;if(p->render)return 0;
    p->gl=dlopen("/System/Library/Frameworks/OpenGL.framework/OpenGL",RTLD_LAZY|RTLD_LOCAL);if(!p->gl)return -1;
    mpv_opengl_init_params init={.get_proc_address=glproc,.get_proc_address_ctx=p->gl};
    mpv_render_param params[]={{MPV_RENDER_PARAM_API_TYPE,(void *)MPV_RENDER_API_TYPE_OPENGL},{MPV_RENDER_PARAM_OPENGL_INIT_PARAMS,&init},{MPV_RENDER_PARAM_INVALID,NULL}};
    int r=mpv_render_context_create(&p->render,p->handle,params);if(r<0){dlclose(p->gl);p->gl=NULL;}return r;
}
int vion_mpv_render(VIONMPV *p,int w,int h,int force){
    if(!p||!p->render||w<=0||h<=0)return 0;
    uint64_t flags=mpv_render_context_update(p->render);if(!(flags&MPV_RENDER_UPDATE_FRAME)&&!force)return 0;
    mpv_opengl_fbo fbo={.fbo=0,.w=w,.h=h,.internal_format=0};int flip=1;
    mpv_render_param params[]={{MPV_RENDER_PARAM_OPENGL_FBO,&fbo},{MPV_RENDER_PARAM_FLIP_Y,&flip},{MPV_RENDER_PARAM_INVALID,NULL}};
    return mpv_render_context_render(p->render,params)<0 ? -1:1;
}
void vion_mpv_release_renderer(VIONMPV *p){if(!p)return;if(p->render){mpv_render_context_free(p->render);p->render=NULL;}if(p->gl){dlclose(p->gl);p->gl=NULL;}}
static int load_entry(VIONMPV *p,const char *url,const char *agent,const char *referer,const char *origin,int64_t *entry_id){
    if(!p||!url)return -1;
    /* Per-file options never bleed into another channel. Only allowlisted header names. */
    char origin_header[2100];char *keys[3];mpv_node values[3];int n=0;
    if(agent&&*agent){keys[n]="user-agent";values[n++]=(mpv_node){.u.string=(char*)agent,.format=MPV_FORMAT_STRING};}
    if(referer&&*referer){keys[n]="referrer";values[n++]=(mpv_node){.u.string=(char*)referer,.format=MPV_FORMAT_STRING};}
    if(origin&&*origin){snprintf(origin_header,sizeof(origin_header),"Origin: %s",origin);keys[n]="http-header-fields";values[n++]=(mpv_node){.u.string=origin_header,.format=MPV_FORMAT_STRING};}
    mpv_node_list opts={.num=n,.values=values,.keys=keys};
    mpv_node args[]={{.u.string="loadfile",.format=MPV_FORMAT_STRING},{.u.string=(char*)url,.format=MPV_FORMAT_STRING},{.u.string="replace",.format=MPV_FORMAT_STRING},{.u.int64=-1,.format=MPV_FORMAT_INT64},{.u.list=&opts,.format=MPV_FORMAT_NODE_MAP}};
    mpv_node_list al={.num=5,.values=args,.keys=NULL};mpv_node cmd={.u.list=&al,.format=MPV_FORMAT_NODE_ARRAY};
    if(!entry_id)return mpv_command_node_async(p->handle,1,&cmd);
    *entry_id=0;
    int r=mpv_command_node(p->handle,&cmd,NULL);
    if(r<0)return r;
    /* loadfile replace returns before the new stream is accessed; the replacement entry is already in the playlist. */
    return mpv_get_property(p->handle,"playlist/0/id",MPV_FORMAT_INT64,entry_id);
}
int vion_mpv_load(VIONMPV *p,const char *url,const char *agent,const char *referer,const char *origin){
    return load_entry(p,url,agent,referer,origin,NULL);
}
int vion_mpv_load_entry(VIONMPV *p,const char *url,const char *agent,const char *referer,const char *origin,int64_t *entry_id){
    return load_entry(p,url,agent,referer,origin,entry_id);
}
int vion_mpv_set(VIONMPV *p,const char *n,const char *v){return p?mpv_set_property_string(p->handle,n,v):-1;}
int vion_mpv_command(VIONMPV *p,const char *a,const char *b,const char *c){const char *args[]={a,b,c,NULL};return p?mpv_command_async(p->handle,0,args):-1;}
int vion_mpv_add_subtitle(VIONMPV *p,const char *path){
    const char *args[]={"sub-add",path,"select",NULL};
    return p&&path?mpv_command(p->handle,args):-1;
}
char *vion_mpv_property(VIONMPV *p,const char *n){return p?mpv_get_property_string(p->handle,n):NULL;}
void vion_mpv_free_string(char *s){if(s)mpv_free(s);}
int vion_mpv_event_entry(VIONMPV *p,int *reason,int *error,int *http_status,int64_t *entry_id,int64_t *insert_id,int *insert_count){
    *reason=*error=*http_status=*insert_count=0;*entry_id=*insert_id=0;if(!p)return 0;
    mpv_event *e=mpv_wait_event(p->handle,0);if(!e)return 0;
    if(e->event_id==MPV_EVENT_START_FILE&&e->data){mpv_event_start_file *data=e->data;*entry_id=data->playlist_entry_id;}
    if(e->event_id==MPV_EVENT_END_FILE&&e->data){mpv_event_end_file *data=e->data;*reason=data->reason;*error=data->error;*entry_id=data->playlist_entry_id;*insert_id=data->playlist_insert_id;*insert_count=data->playlist_insert_num_entries;}
    if(e->event_id==MPV_EVENT_LOG_MESSAGE&&e->data){
        /* Inspect known numeric statuses, do not log stream URL, headers or raw strings. */
        mpv_event_log_message *log=e->data;
        const char *s=log->text?strstr(log->text,"HTTP error "):NULL;if(!s&&log->text)s=strstr(log->text,"HTTP Error ");
        if(s){int code=atoi(s+11);if(code>=400&&code<=599)*http_status=code;}
    }
    return e->event_id;
}
int vion_mpv_event(VIONMPV *p,int *reason,int *error,int *http_status){int64_t entry,insert;int count;return vion_mpv_event_entry(p,reason,error,http_status,&entry,&insert,&count);}
void vion_mpv_destroy(VIONMPV *p){if(!p)return;vion_mpv_release_renderer(p);if(p->handle)mpv_terminate_destroy(p->handle);free(p);}
