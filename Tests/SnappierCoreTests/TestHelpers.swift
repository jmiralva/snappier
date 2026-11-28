import CoreGraphics

/// Jorge's real display arrangement in AppKit global coordinates:
/// the external display is primary at 1x, the built-in sits to its left at 2x.
let external = CGRect(x: 0, y: 0, width: 2560, height: 1440)
let builtIn = CGRect(x: -1512, y: 0, width: 1512, height: 982)

func makeImage(width: Int, height: Int) -> CGImage {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return context.makeImage()!
}
