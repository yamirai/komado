// SPDX-License-Identifier: Apache-2.0
// Writes dist/THIRD_PARTY_LICENSES.txt with the license of every npm package that esbuild folded
// into dist/node.mjs, read from the metafile the build leaves. Packages kept outside the bundle
// (better-sqlite3, pg) are installed with their own license files.
import { readFileSync, readdirSync, realpathSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const meta = JSON.parse(readFileSync("dist/meta.json", "utf8"));
const roots = new Set();
for (const input of Object.keys(meta.inputs)) {
  const match = input.match(/^(.*node_modules\/(?:@[^/]+\/)?[^/@.][^/]*)\//);
  if (match) roots.add(realpathSync(match[1]));
}

const sections = [...roots]
  .map((root) => {
    const pkg = JSON.parse(readFileSync(join(root, "package.json"), "utf8"));
    const file = readdirSync(root).find((name) => /^(licen[cs]e|copying)(\.|$)/i.test(name));
    if (!file) throw new Error(`${pkg.name} has no license file; add its notice by hand.`);
    const text = readFileSync(join(root, file), "utf8").trim();
    return { name: pkg.name, heading: `${pkg.name} ${pkg.version} (${pkg.license})`, text };
  })
  .sort((a, b) => a.name.localeCompare(b.name));

const separator = `\n\n${"-".repeat(72)}\n\n`;
const header =
  "Third-party software bundled into node.mjs. komado itself is licensed under the Apache License,\n" +
  "Version 2.0 (see LICENSE and NOTICE). The notices of Ajv and ajv-formats, whose code the request\n" +
  "validators are generated from, are at the end of node.mjs.";
writeFileSync(
  "dist/THIRD_PARTY_LICENSES.txt",
  [header, ...sections.map((section) => `${section.heading}\n\n${section.text}`)].join(separator) +
    "\n",
);
