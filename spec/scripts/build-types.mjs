// SPDX-License-Identifier: Apache-2.0
// Writes the component schemas of generated/openapi.yaml as TypeScript types in
// generated/typescript/api.ts (D-128). The types are built as text, so no TypeScript compiler API is
// needed. Only the JSON Schema keywords the contract uses are supported; any other keyword stops
// the build rather than producing a type that is wider or narrower than the schema. The server
// sends only the values it knows, so the types are built from the closed schemas (D-129).
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { parse } from "yaml";
import { closeSchema, unknownMarker } from "./close-schemas.mjs";

const input = "generated/openapi.yaml";
const output = "generated/typescript/api.ts";

// The keywords the contract uses. After "description", they only constrain values (or document
// them) and do not change the TypeScript type.
const supported = new Set([
  "type",
  "$ref",
  "enum",
  "anyOf",
  "oneOf",
  "properties",
  "required",
  "items",
  "description",
  "format",
  "pattern",
  "minLength",
  "maxLength",
  "minimum",
  "maximum",
  "minItems",
  "maxItems",
  "discriminator",
]);

const prefix = "#/components/schemas/";
const open = parse(readFileSync(input, "utf8")).components.schemas;
const schemas = Object.fromEntries(
  Object.entries(closeSchema(open, (ref) => open[ref.slice(prefix.length)])).filter(
    ([, schema]) => schema[unknownMarker] !== true,
  ),
);

function refName(ref) {
  if (!ref.startsWith(prefix) || !(ref.slice(prefix.length) in schemas)) {
    throw new Error(`unsupported $ref ${ref}`);
  }
  return ref.slice(prefix.length);
}

function checkKeywords(schema, where) {
  for (const key of Object.keys(schema)) {
    if (!supported.has(key)) throw new Error(`${where}: unsupported keyword ${key}`);
  }
}

/** The TypeScript type of a schema, written at the given indentation. */
function typeOf(schema, indent, where) {
  checkKeywords(schema, where);
  if (schema.$ref) return `components["schemas"][${JSON.stringify(refName(schema.$ref))}]`;
  const members = schema.oneOf ?? schema.anyOf;
  if (members)
    return members.map((member, i) => typeOf(member, indent, `${where}[${i}]`)).join(" | ");
  if (schema.enum) return schema.enum.map((value) => JSON.stringify(value)).join(" | ");
  switch (schema.type) {
    case "string":
      return "string";
    case "integer":
    case "number":
      return "number";
    case "boolean":
      return "boolean";
    case "array": {
      const item = typeOf(schema.items, indent, `${where}.items`);
      return /[|&]/.test(item) ? `(${item})[]` : `${item}[]`;
    }
    case "object":
      return objectType(schema, indent, where);
    default:
      throw new Error(`${where}: unsupported type ${JSON.stringify(schema.type)}`);
  }
}

function objectType(schema, indent, where) {
  const required = new Set(schema.required ?? []);
  const inner = `${indent}  `;
  const lines = Object.entries(schema.properties ?? {}).map(([name, property]) => {
    const optional = required.has(name) ? "" : "?";
    const type = typeOf(property, inner, `${where}.${name}`);
    return `${doc(property, inner)}${inner}${propertyKey(name)}${optional}: ${type};\n`;
  });
  return lines.length ? `{\n${lines.join("")}${indent}}` : "Record<string, never>";
}

/** A property name as written in a type: quoted unless it is an identifier. */
function propertyKey(name) {
  return /^[A-Za-z_$][\w$]*$/.test(name) ? name : JSON.stringify(name);
}

function doc(schema, indent) {
  if (!schema.description) return "";
  return `${indent}/** ${schema.description.replaceAll("*/", "*\\/")} */\n`;
}

const body = Object.keys(schemas)
  .sort()
  .map(
    (name) =>
      `${doc(schemas[name], "    ")}    ${propertyKey(name)}: ${typeOf(schemas[name], "    ", name)};\n`,
  )
  .join("");

mkdirSync("generated/typescript", { recursive: true });
writeFileSync(
  output,
  `// Generated from ${input} by scripts/build-types.mjs. Do not edit.\n` +
    `export interface components {\n  schemas: {\n${body}  };\n}\n`,
);
