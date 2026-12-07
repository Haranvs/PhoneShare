// Draws PhoneShare's 1024x1024 app icon: a laptop sharing Wi-Fi to a phone over a cable.
// Usage: swift icon.swift out.png
import AppKit

let size = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}
let white = NSColor.white
let deep = rgb(0x1D4ED8)

// Background tile (macOS icon grid: 824pt body inset 100pt), with soft drop shadow.
let body = NSRect(x: 100, y: 100, width: 824, height: 824)
let tile = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)
NSGraphicsContext.saveGraphicsState()
let shadow = NSShadow()
shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
shadow.shadowBlurRadius = 24
shadow.shadowOffset = NSSize(width: 0, height: -10)
shadow.set()
rgb(0x2563EB).setFill()
tile.fill()
NSGraphicsContext.restoreGraphicsState()
NSGradient(starting: rgb(0x3B82F6), ending: rgb(0x0891B2))!.draw(in: tile, angle: -90)
// subtle top sheen
NSGraphicsContext.saveGraphicsState()
tile.addClip()
NSGradient(starting: white.withAlphaComponent(0.18), ending: white.withAlphaComponent(0))!
    .draw(in: NSRect(x: 100, y: 560, width: 824, height: 364), angle: -90)
NSGraphicsContext.restoreGraphicsState()

func wifi(center: NSPoint, radii: [CGFloat], width: CGFloat, dot: CGFloat, color: NSColor) {
    color.set()
    for r in radii {
        let arc = NSBezierPath()
        arc.appendArc(withCenter: center, radius: r, startAngle: 45, endAngle: 135)
        arc.lineWidth = width
        arc.lineCapStyle = .round
        arc.stroke()
    }
    NSBezierPath(ovalIn: NSRect(x: center.x - dot, y: center.y - dot, width: dot * 2, height: dot * 2)).fill()
}

// Cable from laptop to phone (drawn first so the devices sit on top of it).
let cable = NSBezierPath()
cable.move(to: NSPoint(x: 560, y: 360))
cable.curve(to: NSPoint(x: 755, y: 330), controlPoint1: NSPoint(x: 600, y: 215), controlPoint2: NSPoint(x: 755, y: 215))
cable.lineWidth = 20
cable.lineCapStyle = .round
white.withAlphaComponent(0.9).setStroke()
cable.stroke()

// Laptop
let screen = NSBezierPath(roundedRect: NSRect(x: 190, y: 400, width: 400, height: 270), xRadius: 26, yRadius: 26)
white.withAlphaComponent(0.16).setFill()
screen.fill()
screen.lineWidth = 26
white.setStroke()
screen.stroke()
let base = NSBezierPath(roundedRect: NSRect(x: 150, y: 352, width: 480, height: 36), xRadius: 18, yRadius: 18)
white.setFill()
base.fill()
wifi(center: NSPoint(x: 390, y: 462), radii: [52, 100, 148], width: 24, dot: 17, color: white)

// Phone
let phoneRect = NSRect(x: 660, y: 320, width: 190, height: 360)
NSGraphicsContext.saveGraphicsState()
let pshadow = NSShadow()
pshadow.shadowColor = NSColor.black.withAlphaComponent(0.25)
pshadow.shadowBlurRadius = 18
pshadow.shadowOffset = NSSize(width: 0, height: -6)
pshadow.set()
white.setFill()
NSBezierPath(roundedRect: phoneRect, xRadius: 40, yRadius: 40).fill()
NSGraphicsContext.restoreGraphicsState()
let pscreen = NSBezierPath(roundedRect: phoneRect.insetBy(dx: 16, dy: 16), xRadius: 26, yRadius: 26)
NSGradient(starting: rgb(0xDBEAFE), ending: rgb(0xCFFAFE))!.draw(in: pscreen, angle: -90)
deep.setFill()
NSBezierPath(roundedRect: NSRect(x: 730, y: 645, width: 50, height: 12), xRadius: 6, yRadius: 6).fill()
wifi(center: NSPoint(x: 755, y: 455), radii: [30, 58, 86], width: 16, dot: 11, color: deep)

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
