import AppKit
// sleepywear app icon: the RingMark band on the dark `background` colour.
let size = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSColor(srgbRed: 0x0B/255, green: 0x0B/255, blue: 0x0C/255, alpha: 1).setFill()
NSRect(x: 0, y: 0, width: size, height: size).fill()
let band = NSBezierPath(ovalIn: NSRect(x: 292, y: 292, width: 440, height: 440))
band.lineWidth = 84
NSColor(srgbRed: 0xF6/255, green: 0xF6/255, blue: 0xF5/255, alpha: 1).setStroke()
band.stroke()
NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
