import AppKit

final class Root: NSView {
    var laysOut: () -> Void = {}, themeChanged: () -> Void = {}, dropped: (String) -> Void = { _ in }, drags: (Bool) -> Void = { _ in }

    override var isFlipped: Bool { true }
    override func setFrameSize(_ size: NSSize) {
        let isNew = size != frame.size
        super.setFrameSize(size)
        if isNew { laysOut() }
    }
    override func viewDidChangeEffectiveAppearance() { themeChanged() }

    private func path(_ info: NSDraggingInfo) -> String? {
        (info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.first?.path
    }

    override func draggingEntered(_ info: NSDraggingInfo) -> NSDragOperation {
        guard path(info) != nil else { return [] }
        drags(true)
        return .copy
    }

    override func draggingExited(_ info: NSDraggingInfo?) { drags(false) }
    override func draggingEnded(_ info: NSDraggingInfo) { drags(false) }

    override func performDragOperation(_ info: NSDraggingInfo) -> Bool {
        guard let path = path(info) else { return false }
        dropped(path)
        return true
    }
}
