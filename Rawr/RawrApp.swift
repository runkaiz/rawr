//
//  RawrApp.swift
//  Rawr
//
//  Created by Runkai Zhang on 4/29/25.
//

import SwiftUI
import UniformTypeIdentifiers

@main
struct RawrApp: App {
    var body: some Scene {
        DocumentGroup(newDocument: RawrDocument()) { file in
            ContentView(document: file.$document)
                .frame(minWidth: 900, minHeight: 700)
                .navigationTitle("Rawr Editor")
        }
        .defaultSize(width: 1440, height: 940)
        .commands { EditorCommands() }

        #if os(macOS)
        Settings {
            SettingsView()
        }
        #endif
    }

    func openRAWImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.rawImage, .dng, UTType("public.camera-raw-image")!]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true

        if panel.runModal() == .OK {
            guard let url = panel.url else { return }

            // For sandboxed apps, we need to access the security-scoped resource
            if url.startAccessingSecurityScopedResource() {
                defer { url.stopAccessingSecurityScopedResource() }

                // Open the file in a new window
                NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
                    if let error = error {
                        print("Error opening document: \(error)")
                    }
                }
            }
        }
    }
}

private struct EditorCommands: Commands {
    @FocusedValue(\.editorActions) private var editor
    @FocusedValue(\.graphZoom) private var graph

    var body: some Commands {
        CommandGroup(after: .saveItem) {
            Button("Export…") { editor?.export?() }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(editor?.export == nil)
            Button("Batch Export…") { editor?.batchExport?() }
                .keyboardShortcut("e", modifiers: [.command, .option, .shift])
                .disabled(editor?.batchExport == nil)
        }
        CommandGroup(after: .toolbar) {
            Button("Toggle Logs") { editor?.toggleLogs() }
                .keyboardShortcut("l", modifiers: [.command, .option])
                .disabled(editor == nil)
            Divider()
            Button("Zoom Graph In") { graph?.zoomIn() }
                .keyboardShortcut("+")
                .disabled(graph == nil)
            Button("Zoom Graph Out") { graph?.zoomOut() }
                .keyboardShortcut("-")
                .disabled(graph == nil)
            Button("Reset Graph Zoom") { graph?.reset() }
                .keyboardShortcut("0")
                .disabled(graph == nil)
        }
    }
}
