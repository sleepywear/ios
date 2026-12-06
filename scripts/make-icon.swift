import AppKit
import CoreImage
// sleepywear app icon from the brand pack's ring artwork (docs/brand/light/icon-1024.png):
//   swift scripts/make-icon.swift <ring.png> <out.png> [dark|tinted]
// Default: the ring on the dark `background` colour. `dark`: on transparent, for iOS's dark icons.
// `tinted`: greyscale on transparent, for tinted icons.
let args = CommandLine.arguments
let variant = args.count > 3 ? args[3] : "default"
let size = 1024
var ring = CIImage(contentsOf: URL(fileURLWithPath: args[1]))!
if variant == "tinted" { ring = ring.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0]) }
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
if variant == "default" {
    NSColor(srgbRed: 0x0B/255, green: 0x0B/255, blue: 0x0C/255, alpha: 1).setFill()
    NSRect(x: 0, y: 0, width: size, height: size).fill()
}
// The artwork carries its own margin; at 88% the ring sits inside the icon's safe area.
let side = CGFloat(size) * 0.88, inset = (CGFloat(size) - side) / 2
let image = NSImage(size: ring.extent.size)
image.addRepresentation(NSCIImageRep(ciImage: ring))
image.draw(in: NSRect(x: inset, y: inset, width: side, height: side))
NSGraphicsContext.current = nil
let out = URL(fileURLWithPath: args[2])
if variant == "default" {
    // The App Store refuses an icon with an alpha channel, so the submitted variant is flattened.
    let flat = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                         space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    flat.draw(rep.cgImage!, in: CGRect(x: 0, y: 0, width: size, height: size))
    let destination = CGImageDestinationCreateWithURL(out as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, flat.makeImage()!, nil)
    CGImageDestinationFinalize(destination)
} else {
    try! rep.representation(using: .png, properties: [:])!.write(to: out)
}
