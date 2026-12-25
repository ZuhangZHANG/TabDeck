import SwiftUI

/// Only retained while a user-initiated download is running.
@MainActor
enum DownloadPanel {
    static func show(_ installer: UpdateInstaller, language: AppLanguage, parent: NSWindow?,
                     cancel: @escaping () -> Void) -> NSPanel {
        let content = NSHostingView(rootView: HStack(spacing: 16) {
            ProgressView().controlSize(.regular)
            VStack(alignment: .leading, spacing: 5) {
                Text(language[.downloading]).fontWeight(.semibold)
                Text(installer.name + " · " + ByteCountFormatter.string(fromByteCount: installer.bytes, countStyle: .file))
                    .font(.callout).foregroundStyle(.secondary)
            }
            Button(language[.cancel], action: cancel).keyboardShortcut(.cancelAction)
        }.padding(22).fixedSize())
        let panel = NSPanel(contentRect: CGRect(origin: .zero, size: content.fittingSize),
                            styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        panel.titlebarAppearsTransparent = true
        panel.titleVisibility = .hidden
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.contentView = content
        if let parent, parent.isVisible, parent.attachedSheet == nil {
            parent.beginSheet(panel)
        } else {
            panel.center()
            panel.makeKeyAndOrderFront(nil)
        }
        return panel
    }
}
