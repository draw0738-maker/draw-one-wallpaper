import AppKit

// Convert the source into a translucent plate, omitting its neutral paper.
// The night plate contains only light above the navy background. Thus dark
// areas of the portrait do not dim text. Day works in the opposite direction.
func pigment(_ source: CGImage, day: Bool, soft: Bool = false) -> CGImage? {
  let w = source.width
  let h = source.height
  guard let rgb = CGColorSpace(name: CGColorSpace.sRGB),
    let ctx = CGContext(
      data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 4 * w, space: rgb,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
    ),
    let data = ctx.data?.assumingMemoryBound(to: UInt8.self)
  else { return nil }
  ctx.draw(source, in: CGRect(x: 0, y: 0, width: w, height: h))
  for i in stride(from: 0, to: w * h * 4, by: 4) {
    let r = day ? max(0, 237 - Int(data[i])) : max(0, Int(data[i]) - 20)
    let g = day ? max(0, 239 - Int(data[i + 1])) : max(0, Int(data[i + 1]) - 25)
    let b = day ? max(0, 247 - Int(data[i + 2])) : max(0, Int(data[i + 2]) - 37)
    let m = max(r, g, b)
    if m == 0 {
      data[i] = 0
      data[i + 1] = 0
      data[i + 2] = 0
      data[i + 3] = 0
      continue
    }
    let a = day ? min(255, m * (soft ? 13 : 12) / 10) : min(255, m * 3)
    let x = r * a / m
    let y = g * a / m
    let z = b * a / m
    data[i] = UInt8(day ? a - x : x)
    data[i + 1] = UInt8(day ? a - y : y)
    data[i + 2] = UInt8(day ? a - z * (soft ? 100 : 85) / 100 : z)
    data[i + 3] = UInt8(a)
  }
  return ctx.makeImage()
}
