import test from 'node:test';
import assert from 'node:assert/strict';
import {extractDescriptor,firmwareSchemas,registry,decode} from '../inspect-hmi-schema.mjs';
const root=process.env.NBT_HMI_DIR;
test('descriptor extraction rejects wrong length and absent schemas',()=>{
 assert.throws(()=>extractDescriptor(Buffer.from('not a descriptor'),'Common.proto',10),/No valid/);
 assert.throws(()=>extractDescriptor(Buffer.alloc(1),'x.proto',0),/Invalid descriptor length/);
});
test('schema decoder resolves enum names and preserves repeated values',()=>{
 const types={messages:new Map([['Test',{fields:[{name:'type',number:1,type:14,typeName:'.Kind',label:3}]}]]),
   enums:new Map([['Kind',{values:[{name:'AsciiString',value:14},{name:'ResourceId',value:15}]}]])};
 assert.deepEqual(decode(Buffer.from([8,14,8,15]),'Test',types),{type:[{value:14,name:'AsciiString'},{value:15,name:'ResourceId'}]});
});
test('schema decoder rejects missing required fields and incompatible wire types',()=>{
 const types={messages:new Map([['Test',{fields:[{name:'name',number:1,type:9,label:2}]}]]),enums:new Map()};
 assert.throws(()=>decode(Buffer.alloc(0),'Test',types),/Missing required/);
 assert.throws(()=>decode(Buffer.from([8,1]),'Test',types),/Wrong wire type/);
});
test('firmware descriptors prove 14 is ASCII, 15 resource ID, and AssetId is a distinct variant field',{skip:!root},()=>{
 const schemas=firmwareSchemas(root),types=registry(schemas);
 const data=types.enums.get('TEDataType').values;
 assert.equal(data.find(x=>x.value===14).name,'TEDataType_AsciiString');
 assert.equal(data.find(x=>x.value===15).name,'TEDataType_ResourceId');
 assert.equal(types.messages.get('TVariant').fields.find(x=>x.number===11).name,'AssetId');
 assert.equal(types.enums.get('TEOperatorType').values.find(x=>x.value===18).name,'TEOperatorType_IfThenElse');
 assert.equal(types.enums.get('TEProviderSource').values.find(x=>x.value===1).name,'TEProviderSource_IntModelValue');
});
