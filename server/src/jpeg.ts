/** Width and height of a whole JPEG, or null if it isn't one or was cut short. */
export function jpegSize(b: Buffer) {
  if (b.length < 4 || b.readUInt16BE(0) !== 0xffd8 || b.readUInt16BE(b.length - 2) !== 0xffd9) return null
  for (let i = 2; i + 9 < b.length && b[i] === 0xff; i += 2 + b.readUInt16BE(i + 2)) {
    // Any number of these may come before a marker.
    while (b[i + 1] === 0xff && i + 10 < b.length) i++
    const kind = b[i + 1]
    if (kind >= 0xc0 && kind <= 0xcf && ![0xc4, 0xc8, 0xcc].includes(kind)) {
      const height = b.readUInt16BE(i + 5), width = b.readUInt16BE(i + 7)
      return width && height ? { height, width } : null
    }
  }
  return null
}
