import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {extractDescriptor,firmwareSchemas,registry,decode} from '../inspect-hmi-schema.mjs';
import {patchPanel} from '../make-home-branding.mjs';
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
test('version 32 declares an ASCII operation while supplying AssetId; factory uses a direct asset binding',{skip:!root},()=>{
 const types=registry(firmwareSchemas(root));
 const bytes=fs.readFileSync(path.join(root,'data/ro/bmw/id6l/widget/LT_State_ID6L_CarPlay_Pad.pbw'));
 const panel=b=>decode(b,'HmiWidget.TWidgetCollection',types).widget.find(x=>x.type.valueString==='eWidgetType_CarPlayPanel');
 const image=p=>p.child.find(x=>x.identifier.valueString==='CarPlayPad').modelbinding.find(x=>x.key.valueString==='eParam_AssetId').binding;
 const stock=panel(bytes),modified=panel(patchPanel(bytes));
 assert.equal(image(stock).key.valueString,'eParam_AssetId_Pad');
 assert.equal(image(stock).provider.source.name,'TEProviderSource_IntModelValue');
 const operation=image(modified).provider.operation;
 assert.equal(operation.dataType[1].name,'TEDataType_AsciiString');
 assert.equal(operation.operand[1].provider.variant.AssetId,'NbtAad_Pad');
 // The default CP asset is also identified by TVariant.AssetId; it is not
 // evidence that an ASCII conditional can switch that value representation.
 assert.ok(JSON.stringify(stock).includes('"AssetId":"AppleCarPlay_Pad"'));
 assert.ok(stock.layout?.length);
 assert.deepEqual(modified.layout,stock.layout);
});
