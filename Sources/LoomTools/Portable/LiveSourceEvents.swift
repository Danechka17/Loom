#if DEBUG
import Foundation

final class LoomSourceEvents {
    #if canImport(CoreServices)
    private final class Context {
        let changed: ([String], Bool) -> Void
        init(_ changed: @escaping ([String], Bool) -> Void) { self.changed = changed }
    }

    private static let key = DispatchSpecificKey<Context>()
    private let stream: FSEventStreamRef

    init?(_ directories: [String], on queue: DispatchQueue, _ changed: @escaping ([String], Bool) -> Void) {
        guard !directories.isEmpty else { return nil }
        queue.setSpecific(key: Self.key, value: Context(changed))
        let callback: FSEventStreamCallback = { _, _, count, paths, flags, _ in
            guard let context = DispatchQueue.getSpecific(key: LoomSourceEvents.key), let paths = unsafeBitCast(paths, to: CFArray.self) as? [String] else { return }
            context.changed(paths, (0 ..< count).contains { flags[$0] & FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs) != 0 })
        }
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer)
        guard let stream = FSEventStreamCreate(nil, callback, nil, directories as CFArray, UInt64(kFSEventStreamEventIdSinceNow), 0.04, flags) else { return nil }
        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, queue)
        guard FSEventStreamStart(stream) else { return nil }
    }

    deinit {
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }
    #elseif os(Linux)
    private let source: DispatchSourceRead

    init?(_ directories: [String], on queue: DispatchQueue, _ changed: @escaping ([String], Bool) -> Void) {
        let descriptor = inotify_init1(Int32(IN_NONBLOCK | IN_CLOEXEC))
        guard descriptor >= 0 else { return nil }
        let mask = UInt32(IN_CLOSE_WRITE | IN_MOVED_TO | IN_DELETE | IN_CREATE)
        var watched: [Int32: String] = [:]
        for root in directories {
            for package in (try? FileManager.default.contentsOfDirectory(atPath: root)) ?? [] {
                let sources = URL(fileURLWithPath: root).appendingPathComponent(package).appendingPathComponent("Sources")
                for case let file as URL in FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) ?? NSEnumerator() where ["loom", "json"].contains(file.pathExtension) {
                    let directory = file.deletingLastPathComponent().path
                    let watch = inotify_add_watch(descriptor, directory, mask)
                    guard watch >= 0 else { close(descriptor); return nil }
                    watched[watch] = directory
                }
            }
        }
        source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)
        source.setEventHandler {
            var buffer = [UInt8](repeating: 0, count: 65536)
            let count = read(descriptor, &buffer, buffer.count)
            var paths: [String] = []
            var offset = 0
            while offset < count {
                let event = buffer.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: inotify_event.self) }
                let end = offset + MemoryLayout<inotify_event>.size + Int(event.len)
                let name = buffer[offset + MemoryLayout<inotify_event>.size ..< end].prefix { $0 != 0 }
                if let directory = watched[event.wd] {
                    let path = directory + "/" + String(decoding: name, as: UTF8.self)
                    paths.append(path)
                    if event.mask & UInt32(IN_CREATE | IN_ISDIR) == UInt32(IN_CREATE | IN_ISDIR), case let watch = inotify_add_watch(descriptor, path, mask), watch >= 0 { watched[watch] = path }
                }
                offset = end
            }
            changed(paths, false)
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
    }

    deinit { source.cancel() }
    #else
    init?(_ directories: [String], on queue: DispatchQueue, _ changed: @escaping ([String], Bool) -> Void) { nil }
    #endif
}
#endif
