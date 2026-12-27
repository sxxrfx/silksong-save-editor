import AppKit
import Core
import Files
import ImageIO
import IOSurface

final class Pictures {
    static let across = 26, down = 23
    private let folder: String
    private var unpacked: (surface: IOSurface, image: CGImage)?
    private let unpacking = DispatchGroup()
    private var crest: (index: Int, image: CGImage)?

    /// Unpacks the sheet on another thread, while the rest of the app starts.
    init(_ folder: String) {
        self.folder = folder
        DispatchQueue.global(qos: .userInteractive).async(group: unpacking) { [self] in unpacked = Pictures.unpack(folder + "/pictures.webp") }
    }

    private var ready: (surface: IOSurface, image: CGImage)? {
        unpacking.wait()
        return unpacked
    }

    /// macOS shows this memory as it is, so the 5 MB are there once and not three times.
    var sheet: IOSurface? { ready?.surface }
    var image: CGImage? { ready?.image }

    private static func open(_ path: String) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    private static let colours = CGColorSpace(name: CGColorSpace.sRGB)!
    private static let form = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

    private static func unpack(_ path: String) -> (IOSurface, CGImage)? {
        guard let packed = open(path),
              let surface = IOSurface(properties: [.width: packed.width, .height: packed.height, .bytesPerElement: 4, .pixelFormat: 0x42475241 /* BGRA */]) else { return nil }
        let across = surface.bytesPerRow, box = CGRect(x: 0, y: 0, width: packed.width, height: packed.height)
        IOSurfaceSetValue(surface, kIOSurfaceColorSpace, CGColorSpace.sRGB)
        surface.lock(options: [], seed: nil)
        CGContext(data: surface.baseAddress, width: packed.width, height: packed.height, bitsPerComponent: 8, bytesPerRow: across, space: colours, bitmapInfo: form)?.draw(packed, in: box)
        surface.unlock(options: [], seed: nil)
        // The surface stays as long as the app, so nothing has to let go of its memory.
        guard let bytes = CGDataProvider(dataInfo: nil, data: surface.baseAddress, size: across * packed.height, releaseData: { _, _, _ in }),
              let image = CGImage(width: packed.width, height: packed.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: across, space: colours,
                                  bitmapInfo: CGBitmapInfo(rawValue: form), provider: bytes, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return (surface, image)
    }

    private static func draw(_ image: CGImage, _ part: NSRect, _ width: Int, _ height: Int) -> CGImage? {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: colours, bitmapInfo: form)
        guard let part = image.cropping(to: part) else { return nil }
        context?.interpolationQuality = .high
        context?.draw(part, in: NSRect(x: 0, y: 0, width: width, height: height))
        return context?.makeImage()
    }

    static func place(_ picture: Int) -> NSRect {
        NSRect(x: Double(picture % across) / Double(across), y: Double(picture / across) / Double(down), width: 1 / Double(across), height: 1 / Double(down))
    }

    /// The last one stays, because its panel is drawn again after every change.
    func crest(_ index: Int) -> CGImage? {
        if let crest, crest.index == index { return crest.image }
        guard let packed = Pictures.open(folder + "/crests.webp"),
              let image = Pictures.draw(packed, NSRect(x: index * 240, y: 0, width: 240, height: 240), 240, 240) else { return nil }
        crest = (index, image)
        return image
    }

    func drop() { crest = nil }

    func draw(_ picture: Int?, in box: NSRect, alpha: CGFloat = 1) {
        guard let sheet = ready?.image, let picture, let context = NSGraphicsContext.current?.cgContext else { return }
        let size = sheet.width / Pictures.across
        guard let part = sheet.cropping(to: NSRect(x: picture % Pictures.across * size, y: picture / Pictures.across * size, width: size, height: size)) else { return }
        Pictures.draw(part, in: box, context, alpha)
    }

    static func draw(_ image: CGImage, in box: NSRect, _ context: CGContext, _ alpha: CGFloat = 1) {
        context.saveGState()
        context.translateBy(x: box.minX, y: box.maxY)
        context.scaleBy(x: 1, y: -1)
        context.setAlpha(alpha)
        context.interpolationQuality = .high
        context.draw(image, in: NSRect(origin: .zero, size: box.size))
        context.restoreGState()
    }
}
