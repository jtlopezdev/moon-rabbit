import AppKit
import Synchronization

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
    var file: URL? { receivedFile.withLock { $0 } }

    init(data: Data = Data()) {
        self.data = data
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
        let file = destinationDir.appending(path: "Screenshot.png")
        do {
            try data.write(to: file)
            receivedFile.withLock { $0 = file }
            reader(file, nil)
        } catch {
            reader(file, error)
        }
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
