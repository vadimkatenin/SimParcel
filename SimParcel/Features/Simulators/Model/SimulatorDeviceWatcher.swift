import CoreServices
import Foundation

/// Watches each device's `device.plist`, which CoreSimulator rewrites on every state change.
struct SimulatorDeviceWatcher: SimulatorChangeObserving {
    private final class Sink: Sendable {
        let continuation: AsyncStream<Void>.Continuation
        /// Resolved paths with a trailing slash.
        let folderPrefixes: [String]

        init(continuation: AsyncStream<Void>.Continuation, folderPrefixes: [String]) {
            self.continuation = continuation
            self.folderPrefixes = folderPrefixes
        }

        func reports(_ path: String) -> Bool {
            path.hasSuffix("/device.plist") && folderPrefixes.contains { path.hasPrefix($0) }
        }
    }

    private let folders: [URL]

    private static let latency: CFTimeInterval = 0.5

    init(folders: [URL] = SimulatorDeviceWatcher.deviceSetFolders) {
        self.folders = folders
    }

    /// The standard and Canvas device sets.
    static var deviceSetFolders: [URL] {
        let developer = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Developer", isDirectory: true)
        return [
            developer.appendingPathComponent("CoreSimulator/Devices", isDirectory: true),
            developer.appendingPathComponent("Xcode/UserData/Previews/Simulator Devices", isDirectory: true)
        ]
    }

    /// Watches the nearest existing parent, so a device set created later is still seen.
    func changes() -> AsyncStream<Void> {
        let (changes, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let watched = folders.map(Self.watchedLocation)
        let paths = Array(Set(watched.map(\.root)))
        let prefixes = watched.map { $0.folder.hasSuffix("/") ? $0.folder : $0.folder + "/" }
        let sink = Unmanaged.passRetained(Sink(continuation: continuation, folderPrefixes: prefixes))
        var context = FSEventStreamContext(
            version: 0,
            info: sink.toOpaque(),
            retain: nil,
            release: { info in
                if let info {
                    Unmanaged<Sink>.fromOpaque(info).release()
                }
            },
            copyDescription: nil
        )

        let callback: FSEventStreamCallback = { _, info, _, eventPaths, _, _ in
            guard let info,
                  let paths = Unmanaged<CFArray>.fromOpaque(eventPaths).takeUnretainedValue() as? [String] else {
                return
            }

            let sink = Unmanaged<Sink>.fromOpaque(info).takeUnretainedValue()
            if paths.contains(where: sink.reports) {
                sink.continuation.yield()
            }
        }

        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents)
        guard !paths.isEmpty,
              let stream = FSEventStreamCreate(
                  kCFAllocatorDefault,
                  callback,
                  &context,
                  paths as CFArray,
                  FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
                  Self.latency,
                  flags
              ) else {
            sink.release()
            continuation.finish()
            return changes
        }

        nonisolated(unsafe) let watchedStream = stream
        FSEventStreamSetDispatchQueue(watchedStream, DispatchQueue(label: "SimParcel.SimulatorDeviceWatcher"))
        FSEventStreamStart(watchedStream)
        continuation.onTermination = { _ in
            FSEventStreamStop(watchedStream)
            FSEventStreamInvalidate(watchedStream)
            FSEventStreamRelease(watchedStream)
        }

        return changes
    }

    /// Resolved the way FSEvents reports paths (`/private/var`, not `/var`).
    private static func watchedLocation(of folder: URL) -> (root: String, folder: String) {
        var root = folder.standardizedFileURL
        var missingComponents: [String] = []
        while !FileManager.default.fileExists(atPath: root.path), root.pathComponents.count > 1 {
            missingComponents.insert(root.lastPathComponent, at: 0)
            root = root.deletingLastPathComponent()
        }

        let resolvedPath = realpath(root.path, nil).map { pointer in
            defer {
                free(pointer)
            }

            return String(cString: pointer)
        }

        let resolvedRoot = URL(fileURLWithPath: resolvedPath ?? root.path, isDirectory: true)
        let resolvedFolder = missingComponents.reduce(resolvedRoot) { $0.appendingPathComponent($1, isDirectory: true) }
        return (resolvedRoot.path, resolvedFolder.path)
    }
}
