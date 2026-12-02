import CoreServices
import Foundation

/// Watches each device's `device.plist`, which CoreSimulator rewrites on every state change.
struct SimulatorDeviceWatcher: SimulatorChangeObserving {
    private final class Sink: Sendable {
        let continuation: AsyncStream<Void>.Continuation

        init(continuation: AsyncStream<Void>.Continuation) {
            self.continuation = continuation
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

    /// Ends at once when no device set exists yet.
    func changes() -> AsyncStream<Void> {
        let (changes, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let paths = folders.map(\.path).filter { FileManager.default.fileExists(atPath: $0) }
        let sink = Unmanaged.passRetained(Sink(continuation: continuation))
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
                  let paths = Unmanaged<CFArray>.fromOpaque(eventPaths).takeUnretainedValue() as? [String],
                  paths.contains(where: { $0.hasSuffix("/device.plist") }) else {
                return
            }

            Unmanaged<Sink>.fromOpaque(info).takeUnretainedValue().continuation.yield()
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
}
