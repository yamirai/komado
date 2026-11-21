// SPDX-License-Identifier: Apache-2.0

const startsWith = (data: Uint8Array, bytes: number[], offset = 0) =>
  bytes.every((byte, i) => data[offset + i] === byte);
const ascii = (text: string) => [...text].map((c) => c.charCodeAt(0));

/** Whether the bytes are of the declared type: image signatures, or UTF-8 text for HTML. */
export function matchesMediaType(data: Uint8Array, mediaType: string): boolean {
  switch (mediaType) {
    case "image/png":
      return startsWith(data, [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
    case "image/jpeg":
      return startsWith(data, [0xff, 0xd8, 0xff]);
    case "image/webp":
      return startsWith(data, ascii("RIFF")) && startsWith(data, ascii("WEBP"), 8);
    case "text/html":
      try {
        new TextDecoder("utf-8", { fatal: true, ignoreBOM: false }).decode(data);
        return true;
      } catch {
        return false;
      }
    default:
      return false;
  }
}
