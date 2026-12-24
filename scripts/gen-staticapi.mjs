// SPDX-License-Identifier: GPL-3.0-or-later
//
// Generates staticapi.json (Koha plugin static_routes: exactly the one built
// script) and bundle.json (its hashed name, for opac_js).

import { readdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

const pluginDir = fileURLToPath(new URL('../Koha/Plugin/Waitspan/', import.meta.url));
const files = readdirSync(join(pluginDir, 'assets'));
const [js] = files;
if (files.length !== 1 || !/^waitspan-[\w-]+\.js$/.test(js)) throw new Error(`unexpected assets: ${files.join(', ')}`);

const failure = (description) => ({
  description,
  schema: {
    type: 'object',
    properties: { error: { description: 'An explanation for the error', type: 'string' } },
  },
});
const spec = {
  [`/assets/${js}`]: {
    get: {
      'x-mojo-to': 'Static#get',
      tags: ['pluginStatic'],
      responses: {
        200: { description: 'File found', schema: { type: 'file' } },
        400: failure('Bad request'),
        404: failure('File not found'),
        500: failure('Internal server error'),
      },
    },
  },
};

const write = (name, data) => writeFileSync(join(pluginDir, name), JSON.stringify(data, null, 2) + '\n');
write('staticapi.json', spec);
write('bundle.json', { js });
console.log(`${js}: 1 route`);
