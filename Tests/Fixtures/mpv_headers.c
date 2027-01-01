#include "VIONMPVBridge.h"
#include <stdio.h>
#include <unistd.h>
#include <string.h>
static int load(VIONMPV *p,const char *url,const char *ua,const char *ref,const char *origin){
 if(vion_mpv_load(p,url,ua,ref,origin)<0)return 1;
 for(int i=0;i<240;i++){int r,e,h;int event=vion_mpv_event(p,&r,&e,&h);if(event==8 || event==21){usleep(500000);return 0;}if(event==7 && r==4)return 2;usleep(25000);}return 3;
}
int main(int argc,char** argv){if(argc!=3)return 9;VIONMPV*p=vion_mpv_create("no",0);if(!p)return 8;vion_mpv_set(p,"vo","null");vion_mpv_set(p,"ao","null");int a=load(p,argv[1],"VION-Synthetic-UA","https://example.invalid/watch","https://example.invalid");int b=load(p,argv[2],"","","");vion_mpv_destroy(p);printf("load_first=%d load_second=%d\n",a,b);return a||b;}
