// Read only the three known DILIH 1.4 data blocks. The upstream packer stores
// two little-endian u64 lengths followed by a single zlib stream. Reject all
// other blocks and never overwrite any existing cached data.
'use strict';
const fs = require('node:fs');
const path = require('node:path');
const zlib = require('node:zlib');
const crypto = require('node:crypto');
const file = fs.readFileSync(process.argv[2]);
const dir = fs.realpathSync(process.argv[3]);
if (fs.readdirSync(dir).length) throw Error('Expected an empty staging directory');
const expected = {
  '9d902376bb973e993dfd6ae338671d073f844f4c652e348cf928bdfbf0b6faee':['atlas-textures.txt','tex-general-pools.txt'],
  '599ac04fa0885c1b514b59d7d9a6fd98156fe4db2f0aaf4f765c929d8d7e118e':['cutscene-pipelines.txt'],
  '68b068cf0b17b651420049adf1902a4ebc438ec5f5281f40c211bb74a98f8560':['atlas-effects.txt','atlas-cells.txt']
};
let i = 16;
while ((i = file.indexOf(Buffer.from([0x78, 0xda]), i + 1)) >= 0) {
  if (file.readUInt32LE(i - 12) || file.readUInt32LE(i - 4)) continue;
  const a = file.readUInt32LE(i - 16);
  const b = file.readUInt32LE(i - 8);
  if (a < 1000 || a + b > 128 * 1024 * 1024) continue;
  let raw;
  try {
    raw = zlib.inflateSync(file.subarray(i), {maxOutputLength: a + b});
  } catch {
    continue; // Unrelated byte sequence.
  }
  if (raw.length !== a + b) continue;
  const key = crypto.createHash('sha256').update(raw).digest('hex');
  const names = expected[key];
  if (!names) continue;
  names.forEach((name, j) => {
    const target = path.join(dir, name);
    const data = j ? raw.subarray(a) : raw.subarray(0, a);
    fs.writeFileSync(target, data, {flag: 'wx'});
    if (!fs.readFileSync(target).equals(data)) throw Error(name);
  });
  delete expected[key];
}
if (Object.keys(expected).length) throw Error('Incomplete release table set');
