#if canImport(UIKit)
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Common UTTypes imported and exported by Roam Control (GPX routes and JSON backups).
enum RoamDocumentContentTypes: Sendable {
    static let gpx: UTType = UTType(filenameExtension: "gpx") ?? .xml
    static let backup: UTType = .json

    static var gpxImportTypes: [UTType] {
        [gpx, .xml]
    }

    static var backupImportTypes: [UTType] {
        [backup]
    }
}

/// Copy-based UIKit document picker for importing backups and GPX files.
///
/// Uses `UIDocumentPickerViewController(forOpeningContentTypes:asCopy: true)` so iOS
/// copies the selected file directly into the app's temporary container rather than
/// returning a security-scoped external URL, avoiding the SideStore / re-signed Files
/// picker hang introduced on some installations (0.9.6).
struct CopyDocumentImportPicker: UIViewControllerRepresentable {
    let contentTypes: [UTType]
    let allowsMultipleSelection: Bool
    let onPick: @MainActor ([URL]) -> Void
    let onCancel: (@MainActor () -> Void)?

    init(
        contentTypes: [UTType],
        allowsMultipleSelection: Bool = false,
        onPick: @escaping @MainActor ([URL]) -> Void,
        onCancel: (@MainActor () -> Void)? = nil
    ) {
        self.contentTypes = contentTypes
        self.allowsMultipleSelection = allowsMultipleSelection
        self.onPick = onPick
        self.onCancel = onCancel
    }

    init(
        contentTypes: [UTType],
        onPickFile: @escaping @MainActor (URL) -> Void,
        onCancel: (@MainActor () -> Void)? = nil
    ) {
        self.contentTypes = contentTypes
        self.allowsMultipleSelection = false
        self.onPick = { @MainActor urls in
            if let first = urls.first {
                onPickFile(first)
            }
        }
        self.onCancel = onCancel
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick, onCancel: onCancel)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let controller = UIDocumentPickerViewController(
            forOpeningContentTypes: contentTypes,
            asCopy: true
        )
        controller.allowsMultipleSelection = allowsMultipleSelection
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {
        context.coordinator.onPick = onPick
        context.coordinator.onCancel = onCancel
    }

    @MainActor
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        var onPick: @MainActor ([URL]) -> Void
        var onCancel: (@MainActor () -> Void)?

        init(
            onPick: @escaping @MainActor ([URL]) -> Void,
            onCancel: (@MainActor () -> Void)?
        ) {
            self.onPick = onPick
            self.onCancel = onCancel
        }

        func documentPicker(
            _ controller: UIDocumentPickerViewController,
            didPickDocumentsAt urls: [URL]
        ) {
            onPick(urls)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onCancel?()
        }
    }
}

/// Copy-based UIKit document picker for exporting GPX tracks and Roam Control backups
/// to the Files app or iCloud Drive without moving the temporary source file.
struct DocumentExportPicker: UIViewControllerRepresentable {
    let urls: [URL]
    let onExport: (@MainActor ([URL]) -> Void)?
    let onCancel: (@MainActor () -> Void)?

    init(
        urls: [URL],
        onExport: (@MainActor ([URL]) -> Void)? = nil,
        onCancel: (@MainActor () -> Void)? = nil
    ) {
        self.urls = urls
        self.onExport = onExport
        self.onCancel = onCancel
    }

    init(
        url: URL,
        onExport: (@MainActor (URL) -> Void)? = nil,
        onCancel: (@MainActor () -> Void)? = nil
    ) {
        self.urls = [url]
        if let onExport {
            self.onExport = { @MainActor exportedURLs in
                if let first = exportedURLs.first {
                    onExport(first)
                }
            }
        } else {
            self.onExport = nil
        }
        self.onCancel = onCancel
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onExport: onExport, onCancel: onCancel)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let controller = UIDocumentPickerViewController(
            forExporting: urls,
            asCopy: true
        )
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {
        context.coordinator.onExport = onExport
        context.coordinator.onCancel = onCancel
    }

    @MainActor
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        var onExport: (@MainActor ([URL]) -> Void)?
        var onCancel: (@MainActor () -> Void)?

        init(
            onExport: (@MainActor ([URL]) -> Void)?,
            onCancel: (@MainActor () -> Void)?
        ) {
            self.onExport = onExport
            self.onCancel = onCancel
        }

        func documentPicker(
            _ controller: UIDocumentPickerViewController,
            didPickDocumentsAt urls: [URL]
        ) {
            onExport?(urls)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onCancel?()
        }
    }
}
#endif
