import Foundation

enum DroppedFiles {
    /// Expands folders and separates supported items from everything else.
    static func collect(from urls: [URL]) -> (supported: [URL], skipped: [URL]) {
        var supported: [URL] = []
        var skipped: [URL] = []

        for url in urls.flatMap(expand) {
            if ItemKind(url: url) == nil {
                skipped.append(url)
            } else {
                supported.append(url)
            }
        }

        return (supported, skipped)
    }

    /// Describes files that were left out of the queue, naming the file when there is only one.
    /// The detail lists the skipped files for a tooltip.
    static func skippedSummary(_ skipped: [URL], addedAny: Bool) -> (message: String, detail: String?)? {
        let names = skipped.map(\.lastPathComponent)
        let detailLimit = 10
        let detail = names.count > detailLimit
            ? (names.prefix(detailLimit) + ["and \(names.count - detailLimit) more"]).joined(separator: "\n")
            : names.joined(separator: "\n")

        switch (names.count, addedAny) {
        case (0, true):
            return nil
        case (0, false):
            return ("Nothing to add.", nil)
        case (1, true):
            return ("Skipped \(names[0]) — it can’t be sent to a simulator.", skipped[0].path)
        case (1, false):
            return ("\(names[0]) can’t be sent to a simulator.", skipped[0].path)
        case (let count, true):
            return ("Skipped \(count) items that can’t be sent to a simulator.", detail)
        case (let count, false):
            return ("None of the \(count) items can be sent to a simulator.", detail)
        }
    }

    private static func expand(_ url: URL) -> [URL] {
        guard url.isFileURL else {
            return [url]
        }

        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        guard values?.isDirectory == true, values?.isPackage != true else {
            return [url]
        }

        let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: [.isRegularFileKey, .isPackageKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        )

        return (enumerator?.allObjects as? [URL] ?? [])
            .filter {
                let values = try? $0.resourceValues(forKeys: [.isRegularFileKey, .isPackageKey])
                return values?.isRegularFile == true || values?.isPackage == true
            }
            .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }
}
