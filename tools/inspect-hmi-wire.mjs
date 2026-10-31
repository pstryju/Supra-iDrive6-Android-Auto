// Read-only inspection of protobuf wire fields in firmware .pbw/.pba files.
// Field numbers/wire types are factual; nested-message detection is heuristic
// without BMW's schema. This tool does not modify or regenerate firmware files.
import fs from 'node:fs';
import { pathToFileURL } from 'node:url';

function varint(bytes, cursor) {
  let value = 0n;
  for (let shift = 0n; shift < 70n; shift += 7n) {
    if (cursor.position >= bytes.length) throw new Error('Truncated varint');
    const byte = bytes[cursor.position++];
    if (shift === 63n && byte > 1) throw new Error('Varint exceeds uint64');
    value |= BigInt(byte & 127) << shift;
    if (!(byte & 128)) return value;
  }
  throw new Error('Varint exceeds uint64');
}

export function readFields(bytes) {
  const cursor = { position: 0 };
  const fields = [];
  while (cursor.position < bytes.length) {
    const offset = cursor.position;
    const tag = varint(bytes, cursor);
    const number = Number(tag >> 3n), wire = Number(tag & 7n);
    if (number < 1 || number > 0x1fffffff) throw new Error('Invalid field number');
    const field = { number, wire, offset };
    if (wire === 0) field.value = varint(bytes, cursor).toString();
    else if (wire === 1 || wire === 5 || wire === 2) {
      const length = wire === 2 ? varint(bytes, cursor) : BigInt(wire === 1 ? 8 : 4);
      if (length > BigInt(bytes.length - cursor.position)) throw new Error('Truncated field');
      field.payloadOffset = cursor.position;
      field.bytes = bytes.subarray(cursor.position, cursor.position + Number(length));
      cursor.position += Number(length);
    } else throw new Error(`Unsupported wire type ${wire}`);
    fields.push(field);
  }
  return fields;
}

function printable(bytes) {
  if (!bytes.length) return null;
  const text = bytes.toString('utf8');
  if (!Buffer.from(text).equals(bytes) || /[\u0000-\u001f\u007f-\u009f]/u.test(text)) return null;
  return text;
}

export function inspect(bytes, depth = 0, budget = { remaining: 100000 }) {
  if (depth > 24) throw new Error('Nested-message depth exceeded');
  return readFields(bytes).map(field => {
    if (--budget.remaining < 0) throw new Error('Field budget exceeded');
    const result = { field: field.number, wire: field.wire, offset: field.offset };
    if (field.value !== undefined) result.value = field.value;
    if (field.bytes) {
      result.length = field.bytes.length;
      const text = printable(field.bytes);
      if (text !== null) result.text = text;
      else if (field.wire === 2 && field.bytes.length && depth < 24) {
        // Arbitrary binary/packed data can also be a valid wire message.
        // Preserve its bytes, and label any recursive decoding as a candidate.
        result.hex = field.bytes.toString('hex');
        try { result.possibleMessage = inspect(field.bytes, depth + 1, budget); }
        catch (error) {
          if (budget.remaining < 0) throw error;
        }
      } else result.hex = field.bytes.toString('hex');
    }
    return result;
  });
}

export function matchingMessages(fields, pattern, path = '') {
  const result = [];
  const counts = new Map();
  for (const field of fields) {
    const index = counts.get(field.field) || 0;
    counts.set(field.field, index + 1);
    const current = `${path}/${field.field}[${index}]`;
    if (field.text && field.text.toLowerCase().includes(pattern.toLowerCase()))
      result.push({ path: current, matchingText: field.text,
        siblings: fields.map(({ possibleMessage, hex, ...sibling }) => sibling) });
    if (field.possibleMessage) result.push(...matchingMessages(field.possibleMessage, pattern, current));
  }
  return result;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [input, pattern] = process.argv.slice(2);
  if (!input) {
    process.stderr.write('Usage: node tools/inspect-hmi-wire.mjs FILE [TEXT]\n');
    process.exitCode = 1;
  } else {
    try {
      const bytes = fs.readFileSync(input);
      const fields = inspect(bytes);
      process.stdout.write(JSON.stringify({ input, bytes: bytes.length,
        note: 'Nested decoding is heuristic; no application schema is known.',
        fields: pattern ? matchingMessages(fields, pattern) : fields }, null, 2) + '\n');
    } catch (error) {
      process.stderr.write(error.message + '\n');
      process.exitCode = 1;
    }
  }
}
