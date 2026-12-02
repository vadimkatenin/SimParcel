import Foundation

@MainActor
protocol ClipboardWriting {
    func copy(_ text: String)
    func copyImage(png: Data)
}
