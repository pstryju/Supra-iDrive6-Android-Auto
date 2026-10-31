import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {readFields} from '../inspect-hmi-wire.mjs';
import {patchTablet,patchPanel,patchAssetBundle,fnv,active} from '../make-home-branding.mjs';
const root=process.env.NBT_HMI_DATA;
const list=(b,n)=>readFields(b).filter(x=>x.number===n);
function name(b){const x=list(b,1)[0];return x?list(x.bytes,2)[0]?.bytes?.toString():'';}
const named=(b,n,s)=>list(b,n).find(x=>name(x.bytes)===s)?.bytes;
function evaluate(expr,flags) {
 const reference=list(expr,1)[0];
 if(reference)return flags[list(reference.bytes,2)[0].bytes.toString()];
 const value=list(expr,2)[0].bytes;
 const constant=list(value,1)[0];
 if(constant)return readFields(constant.bytes)[0].bytes.toString();
 const op=list(value,5)[0].bytes;
 const code=list(op,1)[0].value;
 const args=list(op,3);
 if(code==='18')return evaluate(args[evaluate(args[0].bytes,flags)?1:2].bytes,flags);
 throw Error('Unexpected operation');
}
test('FNV-1a agrees with published test vector',()=>assert.equal(fnv(Buffer.from('hello')),0x4f9f2cab));
test('patch refuses an unknown widget/bundle shape',()=>{
 assert.throws(()=>patchTablet(Buffer.from([0x0a,0])),/Expected exactly one/);
 assert.throws(()=>patchPanel(Buffer.from([0x0a,0])),/Expected exactly one/);
 assert.throws(()=>patchAssetBundle(Buffer.from([0x0a,0])),/Expected exactly one/);
});
test('tablet adds a false AA selector, preserving existing event scripts',{skip:!root},()=>{
 const original=fs.readFileSync(path.join(root,'bmw/id6l/widget/ID56SeeNowTablet.pbw'));
 const before=named(original,1,'ID56_SeeNow_Tablet');
 const after=named(patchTablet(original),1,'ID56_SeeNow_Tablet');
 assert.ok(named(after,5,active));
 assert.deepEqual(list(named(after,5,active),2)[0].bytes,Buffer.from([0x12,0x04,0x0a,0x02,0x08,0x00]));
 assert.ok(named(named(after,3,'CarPlay'),3,active));
 for(const n of [8,9,11,13,18]) assert.deepEqual(list(after,n).map(x=>x.bytes),list(before,n).map(x=>x.bytes));
 assert.deepEqual(named(after,5,'CarPlayVisible'),named(before,5,'CarPlayVisible'));
});
test('panel keeps original geometry, children, visibility and events; switches only resources',{skip:!root},()=>{
 const original=fs.readFileSync(path.join(root,'bmw/id6l/widget/LT_State_ID6L_CarPlay_Pad.pbw'));
 const before=named(original,1,'eWidgetType_CarPlayPanel');
 const after=named(patchPanel(original),1,'eWidgetType_CarPlayPanel');
 assert.deepEqual(list(after,3).map(x=>name(x.bytes)),list(before,3).map(x=>name(x.bytes)));
 assert.deepEqual(named(after,4,'Text'),named(before,4,'Text'));
 assert.deepEqual(named(after,5,'eParam_AssetId_Pad'),named(before,5,'eParam_AssetId_Pad'));
 for(const n of [8,9,11,13,18])assert.deepEqual(list(after,n).map(x=>x.bytes),list(before,n).map(x=>x.bytes));
 for(const child of ['PadTouch','TextTouch','Cursor','CursorOutline','CarPlayPanelBg'])assert.deepEqual(named(after,3,child),named(before,3,child));
 for(const [child,binding,type,aa,cp] of [['CarPlayPad','eParam_AssetId','14','NbtAad_Pad','AppleCarPlay_Pad'],['CarPlayText','Title_Text','10','Android Auto','Apple CarPlay']]){
   const now=named(after,3,child),old=named(before,3,child);
   assert.deepEqual(named(now,3,'eParam_Visible'),named(old,3,'eParam_Visible'));
   for(const oldBinding of list(old,3))if(name(oldBinding.bytes)!==binding)assert.deepEqual(named(now,3,name(oldBinding.bytes)),oldBinding.bytes);
   const expr=list(named(now,3,binding),2)[0].bytes;
   const operation=list(list(expr,2)[0].bytes,5)[0].bytes;
   assert.deepEqual(list(operation,2).map(x=>x.value),['11',type,type]);
   for(const enabled of [false,true])assert.equal(evaluate(expr,{[active]:enabled,eParam_AssetId_Pad:cp,Text:cp}),enabled?aa:cp);
 }
});
test('asset registry preserves every original byte and adds a complete named AA bundle',{skip:!root},()=>{
 const original=fs.readFileSync(path.join(root,'bmw/id6l/widgetasset/resources.pbr'));
 const patched=patchAssetBundle(original);
 assert.deepEqual(patched.subarray(0,original.length),original);
 const old=readFields(original),now=readFields(patched);
 assert.equal(now.length,old.length+1);
 const bundle=now.at(-1).bytes;
 const context=list(bundle,1)[0].bytes;
 assert.equal(list(context,5)[0].bytes.toString(),'NbtAad_Pad');
 assert.equal(list(context,2)[0].bytes.toString(),'bmw/id6l/widgetasset/NbtAad_Pad/widget.pbw');
 const images=list(bundle,2).map(x=>({file:list(x.bytes,2)[0].bytes.toString(),alias:list(x.bytes,5)[0].bytes.toString()}));
 assert.equal(images.length,3);
 for(const image of images){assert.ok(image.file.startsWith('bmw/id6l/widgetasset/NbtAad_Pad/resources/'));assert.equal(image.alias,'resources/'+path.basename(image.file));}
});
