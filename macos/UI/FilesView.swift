import SwiftUI
import AppKit

struct FilesView: View {
    @ObservedObject private var captureState = CaptureState.shared
    @State private var selectedFile: CaptureState.LocalFileInfo?
    @State private var previewImage: NSImage?
    
    var body: some View {
        HSplitView {
            // File list
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Local Screenshots")
                        .font(.headline)
                    
                    Spacer()
                    
                    Text("\(captureState.localFiles.count) files")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    Button(action: {
                        captureState.refreshLocalFiles()
                    }) {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.borderless)
                    .help("Refresh file list")
                }
                
                if captureState.localFiles.isEmpty {
                    VStack {
                        Spacer()
                        HStack {
                            Spacer()
                            VStack(spacing: 8) {
                                Image(systemName: "photo.on.rectangle.angled")
                                    .font(.largeTitle)
                                    .foregroundColor(.secondary)
                                Text("No screenshots yet")
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                        }
                        Spacer()
                    }
                } else {
                    List(captureState.localFiles, selection: $selectedFile) { file in
                        FileRow(file: file)
                            .tag(file)
                    }
                    .listStyle(.bordered)
                    .onChange(of: selectedFile) { _, newValue in
                        if let file = newValue {
                            loadPreview(for: file)
                        } else {
                            previewImage = nil
                        }
                    }
                }
                
                // Storage location
                HStack {
                    Image(systemName: "folder")
                        .foregroundColor(.secondary)
                    Text(captureState.config.dataDirectory)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    
                    Button(action: openStorageFolder) {
                        Image(systemName: "arrow.up.right.square")
                    }
                    .buttonStyle(.borderless)
                    .help("Open in Finder")
                }
            }
            .frame(minWidth: 300)
            
            // Preview pane
            VStack {
                if let image = previewImage, let file = selectedFile {
                    VStack(spacing: 8) {
                        Image(nsImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .cornerRadius(8)
                            .shadow(radius: 2)
                        
                        HStack {
                            Text(file.filename)
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Spacer()
                            Text(file.formattedSize)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding()
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "photo")
                            .font(.system(size: 48))
                            .foregroundColor(.secondary)
                        Text("Select a file to preview")
                            .foregroundColor(.secondary)
                    }
                }
            }
            .frame(minWidth: 300)
        }
    }
    
    private func loadPreview(for file: CaptureState.LocalFileInfo) {
        DispatchQueue.global(qos: .userInitiated).async {
            if let image = NSImage(contentsOfFile: file.path) {
                DispatchQueue.main.async {
                    previewImage = image
                }
            }
        }
    }
    
    private func openStorageFolder() {
        let path = (captureState.config.dataDirectory as NSString).expandingTildeInPath
        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: path)
    }
}

struct FileRow: View {
    let file: CaptureState.LocalFileInfo
    
    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d, yyyy HH:mm:ss"
        return formatter
    }()
    
    var body: some View {
        HStack {
            Image(systemName: "photo")
                .foregroundColor(.blue)
            
            VStack(alignment: .leading, spacing: 2) {
                Text(file.filename)
                    .font(.system(.body, design: .monospaced))
                    .lineLimit(1)
                
                Text(Self.dateFormatter.string(from: file.createdAt))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            Text(file.formattedSize)
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(.vertical, 2)
    }
}

#Preview {
    FilesView()
        .frame(width: 700, height: 400)
}

