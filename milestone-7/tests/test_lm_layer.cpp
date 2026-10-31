// C++98 host regression test: g++ -std=c++98 -I src tests/test_lm_layer.cpp -o /tmp/test_lm_layer && /tmp/test_lm_layer
#include "lm_layer.hpp"
#include <assert.h>
#include <string.h>
#include <stdio.h>
using namespace nbt;
struct Writes { int count,fail; LmRect src,dst; int visible; };
bool writeProperty(void* opaque,const char* property,const LmRect* rect,int visible) {
    Writes& w=*static_cast<Writes*>(opaque);++w.count;
    if(w.count==1){assert(!strcmp(property,"source"));w.src=*rect;}
    if(w.count==2){assert(!strcmp(property,"destination"));w.dst=*rect;}
    if(w.count==3){assert(!strcmp(property,"visibility"));assert(!rect);w.visible=visible;}
    return w.count!=w.fail;
}
int main(int argc,char** argv) {
    const char* path=argc>1?argv[1]:"nbt-lm-layer-test.tmp";
    assert(access(path,F_OK)!=0); // never overwrite someone else's file
    LmLayerSnapshot s;
    const char* original="layer 0x800d0000\n- source region: x=12, y=4, w=1180, h=480\n"
        "- destination region: x=54, y=-46, w=1280, h=480\n- visibility: 0\n";
    assert(lmLayerParse(original,123,s));
    assert(s.geometry.src.x==12&&s.geometry.dst.y==-46&&s.visible==0);
    assert(lmLayerSave(path,s));
    LmLayerSnapshot aa=s;aa.geometry.dst.x=aa.geometry.dst.y=0;aa.visible=1;
    assert(!lmLayerSave(path,aa)); // active original must survive restart/re-show
    LmLayerSnapshot loaded;assert(lmLayerLoad(path,loaded));
    assert(loaded.geometry.dst.x==54&&loaded.visible==0&&loaded.owner==123);
    Writes wrongOwner={0,0,{0,0,0,0,false},{0,0,0,0,false},-1};
    assert(!lmLayerRestore(path,writeProperty,&wrongOwner,456));
    assert(wrongOwner.count==0&&access(path,F_OK)==0);
    Writes failed={0,2,{0,0,0,0,false},{0,0,0,0,false},-1};
    assert(!lmLayerRestore(path,writeProperty,&failed));
    assert(failed.count==3&&failed.visible==0&&access(path,F_OK)==0);
    Writes success={0,0,{0,0,0,0,false},{0,0,0,0,false},-1};
    assert(lmLayerRestore(path,writeProperty,&success));
    assert(success.count==3&&success.src.x==12&&success.dst.x==54&&success.dst.y==-46&&success.visible==0);
    assert(access(path,F_OK)!=0); // clean release; next acquisition samples afresh
    assert(lmLayerSave(path,aa));assert(lmLayerLoad(path,loaded)&&loaded.visible==1);
    assert(remove(path)==0);
    assert(!lmLayerParse("Error: layer not found\n",123,s));
    assert(!lmLayerParse("source region 0 0 1280 480\ndestination region 0 0 1280 480\n",123,s));
    assert(!lmLayerParse("source region 0 0 1280 480\ndestination region 0 0 1280 480\nvisibility 10\n",123,s));
    assert(!lmLayerParse("source region 0 0 1280 0\ndestination region 0 0 1280 480\nvisibility 1\n",123,s));
    FILE* f=fopen(path,"w");assert(f);fputs("NBT_AAD_CP_LAYER_V1 owner 123 src 0 0 1280 480",f);fclose(f);
    assert(!lmLayerLoad(path,loaded));Writes none={0,0,{0,0,0,0,false},{0,0,0,0,false},-1};
    assert(!lmLayerRestore(path,writeProperty,&none)&&none.count==0&&access(path,F_OK)==0);
    assert(remove(path)==0);
    f=fopen(path,"w");assert(f);
    fputs("NBT_AAD_CP_LAYER_V1 owner 123 src 0 0 1280 480 dst 54 -46 1280 480 visible 0 garbage\n",f);fclose(f);
    assert(!lmLayerLoad(path,loaded));assert(remove(path)==0);
    puts("test_lm_layer OK");return 0;
}
