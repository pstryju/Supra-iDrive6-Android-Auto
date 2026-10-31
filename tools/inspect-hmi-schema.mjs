// Read-only decoding using FileDescriptorProto blobs embedded in the owner's
// firmware. Descriptor lengths below come from native protobuf_AddDesc calls,
// not from guessing how bytes in a PBW might nest.
import fs from 'node:fs';
import path from 'node:path';
import {pathToFileURL} from 'node:url';
import {readFields} from './inspect-hmi-wire.mjs';
const first=(b,n)=>readFields(b).find(f=>f.number===n);
const str=(b,n)=>first(b,n)?.bytes?.toString('utf8');
const num=(b,n)=>Number(first(b,n)?.value);
const repeated=(b,n)=>readFields(b).filter(f=>f.number===n);
function enumeration(b) {
 return {name:str(b,1),values:repeated(b,2).map(f=>({name:str(f.bytes,1),value:num(f.bytes,2)}))};
}
function message(b) {
 return {name:str(b,1),fields:repeated(b,2).map(f=>({name:str(f.bytes,1),number:num(f.bytes,3),
   label:num(f.bytes,4),type:num(f.bytes,5),typeName:str(f.bytes,6),default:str(f.bytes,7)})),
   messages:repeated(b,3).map(f=>message(f.bytes)),enums:repeated(b,4).map(f=>enumeration(f.bytes))};
}
function varint(n){const result=[];do{const x=n%128;n=Math.floor(n/128);result.push(x|(n?128:0));}while(n);return Buffer.from(result);}
export function extractDescriptor(binary,name,length) {
 if(!Number.isSafeInteger(length)||length<1)throw Error('Invalid descriptor length');
 const nameBytes=Buffer.from(name);
 const marker=Buffer.concat([Buffer.from([10]),varint(nameBytes.length),nameBytes]);
 for(let offset=binary.indexOf(marker);offset>=0;offset=binary.indexOf(marker,offset+1)) {
   if(offset+length>binary.length)continue;
   const b=binary.subarray(offset,offset+length);
   try {
     const fields=readFields(b);
     if(str(b,1)!==name||repeated(b,1).length!==1)continue;
     // FileDescriptorProto has only these top-level fields in this firmware.
     if(fields.some(f=>f.number<1||f.number>12))continue;
     return {name,package:str(b,2)||'',offset,length,dependencies:repeated(b,3).map(f=>f.bytes.toString()),
       messages:repeated(b,4).map(f=>message(f.bytes)),enums:repeated(b,5).map(f=>enumeration(f.bytes))};
   } catch { /* a filename in another string is not a complete descriptor */ }
 }
 throw Error(`No valid ${name} descriptor of length ${length} found`);
}
export function firmwareSchemas(hmiDirectory) {
 const db=fs.readFileSync(path.join(hmiDirectory,'lib/libhmidb.so'));
 const main=fs.readFileSync(path.join(hmiDirectory,'bin/HmiMain3D'));
 return [
   extractDescriptor(db,'Common.proto',12283),
   extractDescriptor(db,'HmiBase.proto',2244),
   extractDescriptor(db,'HmiAssetDescription.proto',606),
   extractDescriptor(db,'ResourceDefinition.proto',611),
   extractDescriptor(main,'HmiWidget.proto',20718)
 ];
}
export function registry(schemas) {
 const messages=new Map(),enums=new Map();
 function addMessage(m,prefix){const key=prefix+m.name;messages.set(key,m);for(const n of m.messages)addMessage(n,key+'.');for(const e of m.enums)enums.set(key+'.'+e.name,e);}
 for(const s of schemas){const prefix=s.package?s.package+'.':'';for(const m of s.messages)addMessage(m,prefix);for(const e of s.enums)enums.set(prefix+e.name,e);}
 return {messages,enums};
}
export function decode(bytes,type,types,depth=0,budget={left:100000}) {
 if(depth>64)throw Error('Message nesting too deep');
 const schema=types.messages.get(type.replace(/^\./,''));
 if(!schema)throw Error(`Unknown message type: ${type}`);
 const result={};
 for(const raw of readFields(bytes)) {
   if(--budget.left<0)throw Error('Field budget exceeded');
   const f=schema.fields.find(x=>x.number===raw.number);
   const name=f?.name??`unknown_${raw.number}`;
   let value;
   if(!f)value=raw.value??raw.bytes.toString('hex');
   else if(f.type===11){if(raw.wire!==2)throw Error(`Wrong wire type: ${type}.${name}`);value=decode(raw.bytes,f.typeName,types,depth+1,budget);}
   else if(f.type===9){if(raw.wire!==2)throw Error(`Wrong wire type: ${type}.${name}`);value=raw.bytes.toString('utf8');}
   else if(f.type===12)value=raw.bytes.toString('hex');
   else if(f.type===2){if(raw.wire!==5)throw Error(`Wrong float wire type: ${type}.${name}`);value=raw.bytes.readFloatLE();}
   else if(f.type===1){if(raw.wire!==1)throw Error(`Wrong double wire type: ${type}.${name}`);value=raw.bytes.readDoubleLE();}
   else if(f.type===7)value=raw.bytes.readUInt32LE();
   else if(f.type===15)value=raw.bytes.readInt32LE();
   else if(f.type===6)value=raw.bytes.readBigUInt64LE().toString();
   else if(f.type===16)value=raw.bytes.readBigInt64LE().toString();
   else {
     if(raw.wire!==0)throw Error(`Unsupported packed/wire type: ${type}.${name}`);
     const n=BigInt(raw.value);
     if(f.type===8)value=n!==0n;
     else if(f.type===14){const v=Number(BigInt.asIntN(32,n));value={value:v,name:types.enums.get(f.typeName.replace(/^\./,''))?.values.find(x=>x.value===v)?.name??'UNKNOWN'};}
     else if(f.type===5)value=Number(BigInt.asIntN(32,n));
     else if(f.type===17||f.type===18){const v=(n>>1n)^(-(n&1n));value=f.type===17?Number(v):v.toString();}
     else value=n<=BigInt(Number.MAX_SAFE_INTEGER)?Number(n):n.toString();
   }
   if(f?.label===3)(result[name]??=[]).push(value);
   else result[name]=value;
 }
 for(const f of schema.fields)if(f.label===2&&!(f.name in result))throw Error(`Missing required field: ${type}.${f.name}`);
 return result;
}
if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href){
 try {
   const [root,input,type='HmiWidget.TWidgetCollection']=process.argv.slice(2);
   if(!root)throw Error('Usage: node inspect-hmi-schema.mjs HMI_ID5_DIR [PBW_OR_PBR [MESSAGE_TYPE]]');
   const schemas=firmwareSchemas(root);
   console.log(JSON.stringify(input?decode(fs.readFileSync(input),type,registry(schemas)):schemas,null,2));
 }catch(e){console.error(e.message);process.exitCode=1;}
}
