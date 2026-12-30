import Foundation

/// Tells the app when something in a folder changes, so it doesn't have to keep looking.
final class Watching {
    private let source: DispatchSourceFileSystemObject

    init?(_ folder: URL, _ changed: @escaping @Sendable () -> Void) {
        let file = open(folder.path, O_EVTONLY)
        guard file >= 0 else { return nil }
        source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: file, eventMask: [.write, .delete, .rename], queue: .main)
        source.setEventHandler(handler: changed)
        source.setCancelHandler { Darwin.close(file) }
        source.resume()
    }
    deinit { source.cancel() }
}
