import Synchronization

@testable import MoonRabbit

extension PrismTerminalView {
    func receivePromisedFiles(_ receivers: [NSFilePromiseReceiver]) -> Bool {
        receiveDrop(receivers.map(TerminalDropItem.promise))
    }

    func receiveDrop(_ items: [TerminalDropItem]) -> Bool {
        guard let target = session.targets.snapshot() else { return false }
        return receiveDrop(items, for: target)
    }
}

@MainActor
final class FilePromiseProviderFixture: NSObject, NSFilePromiseProviderDelegate {
    nonisolated func filePromiseProvider(
        _ filePromiseProvider: NSFilePromiseProvider, fileNameForType fileType: String
    ) -> String {
        "Screenshot.png"
    }

    nonisolated func filePromiseProvider(
        _ filePromiseProvider: NSFilePromiseProvider, writePromiseTo url: URL,
        completionHandler: @escaping (Error?) -> Void
    ) {
        completionHandler(CocoaError(.featureUnsupported))
    }
}

final class ScreenshotPromiseFixture: NSFilePromiseReceiver {
    private let receivedFile = Mutex<URL?>(nil)
    private let data: Data
    private let name: String
    private let failure: CocoaError?
    private let reportedName: String?
    var file: URL? { receivedFile.withLock { $0 } }

    init(
        data: Data = Data(), name: String = "Screenshot.png", failure: CocoaError? = nil,
        reportedName: String? = nil
    ) {
        self.data = data
        self.name = name
        self.failure = failure
        self.reportedName = reportedName
        super.init()
    }

    required init?(
        pasteboardPropertyList propertyList: Any, ofType type: NSPasteboard.PasteboardType
    ) {
        return nil
    }

    override func receivePromisedFiles(
        atDestination destinationDir: URL, options: [AnyHashable: Any],
        operationQueue: OperationQueue, reader: @escaping (URL, (any Error)?) -> Void
    ) {
        let file = destinationDir.appending(path: name)
        do {
            try data.write(to: file)
            receivedFile.withLock { $0 = file }
            let reported = destinationDir.appending(path: reportedName ?? name)
            reader(failure == nil ? reported : destinationDir, failure)
        } catch {
            reader(file, error)
        }
    }
}

final class DeferredScreenshotPromiseFixture: NSFilePromiseReceiver {
    private(set) var destination: URL?
    private var reader: ((URL, (any Error)?) -> Void)?

    override func receivePromisedFiles(
        atDestination destinationDir: URL, options: [AnyHashable: Any],
        operationQueue: OperationQueue, reader: @escaping (URL, (any Error)?) -> Void
    ) {
        destination = destinationDir
        self.reader = reader
    }

    func finishWriting() throws {
        try finishWriting { destination in
            let file = destination.appending(path: "Screenshot.png")
            try Data([42]).write(to: file)
            return file
        }
    }

    func finishWriting(_ write: (URL) throws -> URL) throws {
        guard let destination, let reader else { throw CocoaError(.fileWriteUnknown) }
        self.reader = nil
        reader(try write(destination), nil)
    }
}

@MainActor
final class FileDropDraggingInfo: NSObject, NSDraggingInfo {
    let draggingPasteboard: NSPasteboard
    var draggingSourceOperationMask: NSDragOperation = .copy
    var draggingFormation: NSDraggingFormation = .none
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var draggingDestinationWindow: NSWindow? { nil }
    var draggingLocation: NSPoint { .zero }
    var draggedImageLocation: NSPoint { .zero }
    nonisolated var draggedImage: NSImage? { nil }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 0 }
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }

    init(_ pasteboard: NSPasteboard) {
        draggingPasteboard = pasteboard
    }

    func slideDraggedImage(to screenPoint: NSPoint) {}
    func resetSpringLoading() {}

    func enumerateDraggingItems(
        options enumOpts: NSDraggingItemEnumerationOptions, for view: NSView?,
        classes classArray: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any],
        using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
    ) {}
}
