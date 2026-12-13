// SPDX-License-Identifier: Apache-2.0
// Closes the contract's open values (D-129) for the server's types and validators. Clients read
// the open schemas, so values added in a later version of v1 do not break them; the server accepts
// and sends only the values it knows. A union is open through a bare `string` member beside string
// literals, or through a member that refers to a model marked `x-komado-unknown`.

export const unknownMarker = "x-komado-unknown";

function isOpenPart(member, members, resolve) {
  if (member.$ref) return resolve(member.$ref)?.[unknownMarker] === true;
  const bareString = Object.keys(member).length === 1 && member.type === "string";
  return (
    bareString &&
    members.some((other) => other !== member && (other.const !== undefined || other.enum))
  );
}

/**
 * A copy of the schema without the open members of its unions and without the marked models in
 * its `$defs`. `resolve` returns the schema a `$ref` points to, or undefined when it is elsewhere.
 */
export function closeSchema(schema, resolve) {
  if (Array.isArray(schema)) return schema.map((item) => closeSchema(item, resolve));
  if (schema === null || typeof schema !== "object") return schema;
  const closed = {};
  for (const [key, value] of Object.entries(schema)) {
    if (key === "anyOf" || key === "oneOf") {
      closed[key] = value
        .filter((member) => !isOpenPart(member, value, resolve))
        .map((member) => closeSchema(member, resolve));
    } else if (key === "$defs") {
      closed[key] = Object.fromEntries(
        Object.entries(value)
          .filter(([, def]) => def[unknownMarker] !== true)
          .map(([name, def]) => [name, closeSchema(def, resolve)]),
      );
    } else {
      closed[key] = closeSchema(value, resolve);
    }
  }
  return closed;
}
