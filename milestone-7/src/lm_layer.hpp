// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
#ifndef NBT_LM_LAYER_HPP
#define NBT_LM_LAYER_HPP
// Snapshot/restore only the native CP layer properties AA actually changes.
// The journal is created exclusively BEFORE mutation, retained on failure,
// and removed only after all restore operations succeed. No factory guesses.
#include "lm_geometry.hpp"
#include <fcntl.h>
#include <unistd.h>

namespace nbt {
static const char* const kCpLayerJournal = "/dev/shmem/nbt-aad-cp-layer";
struct LmLayerSnapshot { LmGeometry geometry; int visible; long owner; };
inline bool lmLayerValid(const LmLayerSnapshot& s) {
    const LmRect& a=s.geometry.src; const LmRect& b=s.geometry.dst;
    return s.owner>0 && s.owner<=2147483647L && (s.visible==0||s.visible==1) && a.valid && b.valid &&
        a.w>0&&a.w<=4096&&a.h>0&&a.h<=2160&&b.w>0&&b.w<=4096&&b.h>0&&b.h<=2160 &&
        a.x>=-16384&&a.x<=16384&&a.y>=-16384&&a.y<=16384 &&
        b.x>=-16384&&b.x<=16384&&b.y>=-16384&&b.y<=16384;
}
inline bool lmLayerParse(const char* text,long owner,LmLayerSnapshot& s) {
    s.geometry=lmParseSurface(text);s.owner=owner;s.visible=-1;
    const char* p=text?strstr(text,"visibility"):NULL;
    if(p) {
        p+=strlen("visibility");while(*p==' '||*p=='\t'||*p==':')++p;
        if((*p=='0'||*p=='1')&&(p[1]==0||p[1]=='\r'||p[1]=='\n'||p[1]==' '||p[1]=='\t'))s.visible=*p-'0';
    }
    return lmLayerValid(s);
}
inline bool lmLayerSave(const char* path,const LmLayerSnapshot& s) {
    if(!lmLayerValid(s))return false;
    int fd=open(path,O_WRONLY|O_CREAT|O_EXCL,0644);
    if(fd<0)return false; // never overwrite a pending original snapshot
    FILE* f=fdopen(fd,"w");if(!f){close(fd);remove(path);return false;}
    const LmGeometry& g=s.geometry;
    bool ok=fprintf(f,"NBT_AAD_CP_LAYER_V1 owner %ld src %d %d %d %d dst %d %d %d %d visible %d\n",
        s.owner,g.src.x,g.src.y,g.src.w,g.src.h,g.dst.x,g.dst.y,g.dst.w,g.dst.h,s.visible)>0;
    if(fflush(f)!=0)ok=false;
    if(fclose(f)!=0)ok=false;
    if(!ok)remove(path);
    return ok;
}
inline bool lmLayerLoad(const char* path,LmLayerSnapshot& s) {
    FILE* f=fopen(path,"r");if(!f)return false;
    LmGeometry& g=s.geometry;
    int n=fscanf(f,"NBT_AAD_CP_LAYER_V1 owner %ld src %d %d %d %d dst %d %d %d %d visible %d",
        &s.owner,&g.src.x,&g.src.y,&g.src.w,&g.src.h,&g.dst.x,&g.dst.y,&g.dst.w,&g.dst.h,&s.visible);
    bool tail=true;int c;while((c=fgetc(f))!=EOF)if(c!=' '&&c!='\t'&&c!='\r'&&c!='\n')tail=false;
    if(ferror(f))tail=false;
    fclose(f);g.src.valid=g.dst.valid=(n==10);
    return n==10&&tail&&lmLayerValid(s);
}
// Called source, destination, visibility, in that order. Visibility comes
// last, including when a geometry operation fails; callers keep the journal.
typedef bool (*LmLayerWrite)(void*,const char*,const LmRect*,int);
inline bool lmLayerApply(const LmLayerSnapshot& s,LmLayerWrite write,void* context) {
    if(!lmLayerValid(s)||!write)return false;
    bool a=write(context,"source",&s.geometry.src,s.visible);
    bool b=write(context,"destination",&s.geometry.dst,s.visible);
    bool c=write(context,"visibility",NULL,s.visible);
    return a&&b&&c;
}
inline bool lmLayerRestore(const char* path,LmLayerWrite write,void* context,long expectedOwner=0) {
    LmLayerSnapshot s;
    if(!lmLayerLoad(path,s)||(expectedOwner&&s.owner!=expectedOwner)||!lmLayerApply(s,write,context))return false;
    return remove(path)==0;
}
} // namespace nbt
#endif
