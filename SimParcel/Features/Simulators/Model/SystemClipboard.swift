import AppKit

struct SystemClipboard: ClipboardWriting {
    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// Adds TIFF too, for apps that don't read PNG.
    func copyImage(png: Data) {
        let item = NSPasteboardItem()
        item.setData(png, forType: .png)
        if let tiff = NSImage(data: png)?.tiffRepresentation {
            item.setData(tiff, forType: .tiff)
        }

        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([item])
    }
}
