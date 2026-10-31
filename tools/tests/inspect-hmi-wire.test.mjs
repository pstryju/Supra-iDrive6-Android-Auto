import assert from 'node:assert/strict';
import { test } from 'node:test';
import { inspect, readFields, matchingMessages } from '../inspect-hmi-wire.mjs';

test('uint64 varints retain precision and repeated fields retain order', () => {
  const bytes = Buffer.from([8, 255, 255, 255, 255, 255, 255, 255, 255, 255, 1, 8, 0]);
  assert.deepEqual(readFields(bytes).map(f => f.value), ['18446744073709551615', '0']);
});
test('reject malformed tags, overflowing varints and truncated payloads', () => {
  for (const bytes of [[0], [128], [10, 4, 65], [13, 1, 2, 3], [9, 1, 2], [11],
    [8, 255, 255, 255, 255, 255, 255, 255, 255, 255, 2]]) {
    assert.throws(() => readFields(Buffer.from(bytes)));
  }
});
test('recognize text inside nested messages and keep non-message bytes', () => {
  const fields = inspect(Buffer.from([10, 4, 18, 2, 65, 65, 18, 2, 0, 255]));
  const matches = matchingMessages(fields, 'aa');
  assert.equal(matches[0].path, '/1[0]/2[0]');
  assert.equal(matches[0].matchingText, 'AA');
  assert.equal(fields[1].hex, '00ff');
  assert.equal(fields[1].possibleMessage, undefined);
});
test('repeated field indices identify each match', () => {
  const fields = inspect(Buffer.from([10, 2, 65, 65, 10, 2, 65, 65]));
  assert.deepEqual(matchingMessages(fields, 'AA').map(m => m.path), ['/1[0]', '/1[1]']);
});
test('field budget bounds recursive inspection', () => {
  assert.throws(() => inspect(Buffer.from([10, 2, 8, 1]), 0, { remaining: 1 }), /budget/);
});
