// Profile-specific PBW edits. Unknown fields are preserved byte for byte.
// No firmware binaries are kept in the repository; input is the owner's dump.
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import {pathToFileURL} from 'node:url';
import {readFields} from './inspect-hmi-wire.mjs';

export const active = 'NbtAadShortcutActive';
const sha = b => crypto.createHash('sha256').update(b).digest('hex');
export function fnv(b) { let v=2166136261; for(const x of b) v=Math.imul(v^x,16777619)>>>0; return v; }
function vint(n) { n=BigInt(n); const out=[]; do { let b=Number(n&127n); n>>=7n; out.push(b|(n?128:0)); } while(n); return Buffer.from(out); }
const scalar=(n,v)=>Buffer.concat([vint(n*8),vint(v)]);
const message=(n,b)=>Buffer.concat([vint(n*8+2),vint(b.length),b]);
const text=(n,s)=>message(n,Buffer.from(s));
const cat=(...xs)=>Buffer.concat(xs);
const ident=s=>text(2,s);
const constantBool=b=>message(2,message(1,scalar(1,b?1:0)));
const ref=(s,scope)=>cat(message(1,ident(s)),message(2,scalar(4,scope)));
const binding=(s,expr)=>cat(message(1,ident(s)),message(2,expr));
const paramBool=s=>message(4,cat(message(1,ident(s)),message(2,scalar(1,0))));
const and=(a,b)=>message(2,message(5,cat(scalar(1,4),scalar(2,11),scalar(2,11),message(3,a),message(3,b))));
const not=a=>message(2,message(5,cat(scalar(1,0),scalar(2,11),message(3,a))));
const asset=s=>message(2,message(1,text(11,s)));
const literal=s=>message(2,message(1,text(3,s)));
const choose=(condition,yes,no,type)=>message(2,message(5,cat(scalar(1,18),scalar(2,11),scalar(2,type),scalar(2,type),message(3,condition),message(3,yes),message(3,no))));
const fields=b=>readFields(b).map((f,i,all)=>({...f,raw:b.subarray(f.offset,all[i+1]?.offset??b.length)}));
const encode=xs=>cat(...xs.map(f=>f.raw));
function named(b) { const id=readFields(b).find(f=>f.number===1); if(!id?.bytes)return ''; return readFields(id.bytes).find(f=>f.number===2)?.bytes?.toString()??''; }
function change(b,number,name,edit) {
  let hits=0;
  const out=fields(b).map(f=>{if(f.number===number&&f.wire===2&&named(f.bytes)===name){++hits;return {...f,raw:message(number,edit(f.bytes))};}return f;});
  if(hits!==1)throw Error(`Expected exactly one ${number}:${name}, got ${hits}`);
  return encode(out);
}
function append(b,number,payload) { return cat(b,message(number,payload)); }
function replaceBinding(b,name,expr) { return change(b,3,name,()=>binding(name,expr)); }
function rename(b,s) { const xs=fields(b); const i=xs.findIndex(f=>f.number===1); xs[i].raw=message(1,ident(s)); return encode(xs); }
export function patchTablet(b) {
 return change(b,1,'ID56_SeeNow_Tablet',root=>{
   root=append(root,5,binding(active,constantBool(false)));
   return change(root,3,'CarPlay',child=>append(child,3,binding(active,ref(active,1))));
 });
}
function patchPanelV31(b) {
 b=change(b,1,'LT_State_ID6L_CarPlay_Pad',root=>{
   root=cat(root,paramBool(active));
   return change(root,3,'CarPlayPanel',child=>append(child,3,binding(active,ref(active,0))));
 });
 return change(b,1,'eWidgetType_CarPlayPanel',root=>{
   // Keep factory CP text/assets, touch targets and event scripts intact.
   const children=readFields(root).filter(f=>f.number===3);
   const pad=children.find(f=>named(f.bytes)==='CarPlayPad')?.bytes;
   const title=children.find(f=>named(f.bytes)==='CarPlayText')?.bytes;
   if(!pad||!title)throw Error('Missing factory pad/title');
   const gate=(b,on,old)=>replaceBinding(b,'eParam_Visible',and(ref(old,0),on?ref(active,0):not(ref(active,0))));
   root=change(root,3,'CarPlayPad',x=>gate(x,false,'eParam_Visible'));
   root=change(root,3,'CarPlayText',x=>gate(x,false,'eParam_CarPlayFocused'));
   let aaPad=gate(rename(pad,'NbtAadPad'),true,'eParam_Visible');
   aaPad=replaceBinding(aaPad,'eParam_AssetId',asset('NbtAad_Pad'));
   let aaTitle=gate(rename(title,'NbtAadText'),true,'eParam_CarPlayFocused');
   aaTitle=replaceBinding(aaTitle,'Title_Text',literal('Android Auto'));
   root=cat(root,paramBool(active),message(3,aaPad),message(3,aaTitle));
   return change(root,9,'CarPlayLayout',layout=>{
     let hits=0;
     const out=fields(layout).map(f=>{
       if(f.number!==2)return f;
       let contents=f.bytes;
       for(const row of readFields(f.bytes).filter(x=>x.number===1)){
         const name=named(row.bytes), mapped={CarPlayPad:'NbtAadPad',CarPlayText:'NbtAadText'}[name];
         if(mapped){contents=append(contents,1,rename(row.bytes,mapped));++hits;}
       }
       return {...f,raw:message(2,contents)};
     });
     if(hits!==2)throw Error('Unexpected factory layout');
     return encode(out);
   });
 });
}

export function patchPanel(b) {
 b=change(b,1,'LT_State_ID6L_CarPlay_Pad',root=>{
   root=cat(root,paramBool(active));
   return change(root,3,'CarPlayPanel',child=>append(child,3,binding(active,ref(active,0))));
 });
 return change(b,1,'eWidgetType_CarPlayPanel',root=>{
   // Keep the entire native layout/child set/visibility/focus untouched.
   // Historical version 32 reproduction, NOT a verified appearance fix.
   // Extracted Common.proto proves 14 is ASCII, not an asset type. Feeding
   // AssetId to this ASCII operation is suspect; see DISPLAY-HANDOFF.md.
   root=cat(root,paramBool(active));
   root=change(root,3,'CarPlayPad',child=>replaceBinding(child,'eParam_AssetId',
     choose(ref(active,0),asset('NbtAad_Pad'),ref('eParam_AssetId_Pad',1),14)));
   return change(root,3,'CarPlayText',child=>replaceBinding(child,'Title_Text',
     choose(ref(active,0),literal('Android Auto'),ref('Text',0),10)));
 });
}

export function patchAssetBundle(b) {
 const bundles=readFields(b).filter(f=>f.number===1&&f.wire===2);
 const matches=bundles.filter(f=>{
   const context=readFields(f.bytes).find(x=>x.number===1)?.bytes;
   return context&&readFields(context).some(x=>x.number===5&&x.bytes?.toString()==='AppleCarPlay_Pad');
 });
 if(matches.length!==1)throw Error('Expected exactly one factory CarPlay asset bundle');
 const cloned=encode(fields(matches[0].bytes).map(f=>{
   if(f.number!==1&&f.number!==2)return f;
   const entry=encode(fields(f.bytes).map(x=>{
     if(x.wire!==2)return x;
     const value=x.bytes.toString();
     if(x.number===2)return {...x,raw:text(2,value.replace('widgetasset/AppleCarPlay_Pad/','widgetasset/NbtAad_Pad/'))};
     if(f.number===1&&x.number===5)return {...x,raw:text(5,'NbtAad_Pad')};
     return x;
   }));
   return {...f,raw:message(f.number,entry)};
 }));
 return append(b,1,cloned);
}

const profiles=[
 ['widget/ID56SeeNowTablet.pbw','e24e0c539d26af669934f3e746e2a6278b7d72ae079145524feb7befbc913ced',patchTablet],
 ['widget/LT_State_ID6L_CarPlay_Pad.pbw','bb694aa0bdc38f4203fbe0718046cfe160e20f041493ce538b8cc0c1fdaba3ed',patchPanel,patchPanelV31],
 ['widgetasset/resources.pbr','31fa118a578cae31d5933d483e1a74828b0cf2ea7987c612bcf49f6ae2846fc5',patchAssetBundle],
 ['widgetasset/AppleCarPlay_Pad/widget.pbw','9505271ef5e2e48eb9f0cfae90c28a46883ececf6b61a92d3c767daab11b1fdb',b=>b]
];
export function build(dataRoot,out) {
 const base=path.join(dataRoot,'bmw/id6l');
 // Validate every input before emitting patches.
 const inputs=profiles.map(([file,hash,patch,previousPatch])=>{const b=fs.readFileSync(path.join(base,file));if(sha(b)!==hash)throw Error(`Unsupported firmware widget: ${file}`);return {file,b,patch,previousPatch};});
 const rows=[];
 for(const {file,b,patch,previousPatch} of inputs){
   const output=file==='widgetasset/AppleCarPlay_Pad/widget.pbw'?'widgetasset/NbtAad_Pad/widget.pbw':file;
   const bytes=patch(b), dest=path.join(out,output);
   fs.mkdirSync(path.dirname(dest),{recursive:true}); fs.writeFileSync(dest,bytes);
   rows.push({source:output,target:'/opt/hmi/ID5/data/ro/bmw/id6l/'+output,original:file===output?fnv(b):0,patched:fnv(bytes),previous:previousPatch?fnv(previousPatch(b)):0});
 }
 for(const name of ['carplay_inactive.png','carplay_selected.png','carplay_touch.png']){
   const source='widgetasset/NbtAad_Pad/resources/'+name;
   const b=fs.readFileSync(path.join(out,source));
   rows.push({source,target:'/opt/hmi/ID5/data/ro/bmw/id6l/'+source,original:0,patched:fnv(b),previous:0});
 }
 const entries=rows.map(r=>`{${JSON.stringify(r.source)},${JSON.stringify(r.target)},${r.original}u,${r.patched}u,${r.previous}u}`).join(',\n');
 fs.writeFileSync(path.join(out,'home_branding_profile.hpp'),`// Generated from verified owner-supplied firmware.\n#define NBT_AAD_BRANDING_PROFILE 1\nstatic const BrandingFile kBrandingFiles[]={\n${entries}\n};\n`);
 fs.writeFileSync(path.join(out,'profile.json'),JSON.stringify({schema:1,files:rows},null,2)+'\n');
 return rows;
}
if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href){try{const [input,out]=process.argv.slice(2);if(!input||!out)throw Error('Usage: node make-home-branding.mjs HMI_DATA_RO OUTPUT');console.log(`Prepared ${build(input,out).length} branding files`);}catch(e){console.error(e.message);process.exitCode=1;}}
