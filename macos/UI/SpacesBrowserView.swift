import SwiftUI
import AppKit

struct SpacesBrowserView: View {
    @State private var selectedBucket: BucketType = .raw
    @State private var currentPath: String = ""
    @State private var objects: [SpacesClient.SpacesObject] = []
    @State private var folders: [String] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var selectedObject: SpacesClient.SpacesObject?
    @State private var previewData: Data?
    @State private var previewText: String?
    
    private let client = SpacesClient.fromConfig()
    
    enum BucketType: String, CaseIterable {
        case raw = "Raw Uploads"
        case processed = "Processed Files"
        
        var bucketName: String {
            switch self {
            case .raw: return AppConfig.shared.current.spaces.bucket ?? ""
            case .processed: return "remember-everything-processed"
            }
        }
        
        var defaultPrefix: String {
            switch self {
            case .raw: return "uploads/"
            case .processed: return "processed/"
            }
        }
    }
    
    var body: some View {
        HSplitView {
            // Left: Browser
            VStack(alignment: .leading, spacing: 0) {
                // Bucket selector
                HStack {
                    Picker("Bucket", selection: $selectedBucket) {
                        ForEach(BucketType.allCases, id: \.self) { bucket in
                            Text(bucket.rawValue).tag(bucket)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: selectedBucket) { _, _ in
                        currentPath = selectedBucket.defaultPrefix
                        Task { await loadObjects() }
                    }
                    
                    Spacer()
                    
                    Button(action: { Task { await loadObjects() } }) {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.borderless)
                    .disabled(isLoading)
                }
                .padding()
                
                // Breadcrumb navigation
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        Button(action: {
                            currentPath = selectedBucket.defaultPrefix
                            Task { await loadObjects() }
                        }) {
                            Image(systemName: "house")
                        }
                        .buttonStyle(.borderless)
                        
                        ForEach(pathComponents) { component in
                            Image(systemName: "chevron.right")
                                .foregroundColor(.secondary)
                                .font(.caption)
                            
                            Button(component.name) {
                                currentPath = component.path
                                Task { await loadObjects() }
                            }
                            .buttonStyle(.link)
                        }
                    }
                    .padding(.horizontal)
                }
                .frame(height: 30)
                
                Divider()
                
                // Content list
                if isLoading {
                    VStack {
                        Spacer()
                        ProgressView("Loading...")
                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                } else if let error = errorMessage {
                    VStack {
                        Spacer()
                        Image(systemName: "exclamationmark.triangle")
                            .font(.largeTitle)
                            .foregroundColor(.orange)
                        Text(error)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding()
                        Button("Retry") {
                            Task { await loadObjects() }
                        }
                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                } else if folders.isEmpty && objects.isEmpty {
                    VStack {
                        Spacer()
                        Image(systemName: "folder")
                            .font(.largeTitle)
                            .foregroundColor(.secondary)
                        Text("No items")
                            .foregroundColor(.secondary)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    List(selection: $selectedObject) {
                        // Folders
                        ForEach(folders, id: \.self) { folder in
                            Button(action: {
                                currentPath = folder
                                Task { await loadObjects() }
                            }) {
                                HStack {
                                    Image(systemName: "folder.fill")
                                        .foregroundColor(.blue)
                                    Text(folderName(from: folder))
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .foregroundColor(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                        
                        // Files
                        ForEach(objects) { obj in
                            HStack {
                                Image(systemName: iconForFile(obj.key))
                                    .foregroundColor(colorForFile(obj.key))
                                
                                VStack(alignment: .leading) {
                                    Text(obj.filename)
                                        .lineLimit(1)
                                    if let date = obj.lastModified {
                                        Text(date, style: .relative)
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                    }
                                }
                                
                                Spacer()
                                
                                Text(obj.formattedSize)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            .tag(obj)
                        }
                    }
                    .listStyle(.bordered)
                    .onChange(of: selectedObject) { _, newValue in
                        if let obj = newValue {
                            Task { await loadPreview(for: obj) }
                        } else {
                            previewData = nil
                            previewText = nil
                        }
                    }
                }
            }
            .frame(minWidth: 350)
            
            // Right: Preview
            VStack {
                if let obj = selectedObject {
                    // Preview header
                    HStack {
                        VStack(alignment: .leading) {
                            Text(obj.filename)
                                .font(.headline)
                            if let date = obj.lastModified {
                                Text(date, format: .dateTime)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        Spacer()
                        Text(obj.formattedSize)
                            .foregroundColor(.secondary)
                    }
                    .padding()
                    
                    Divider()
                    
                    // Preview content
                    if isLoading {
                        Spacer()
                        ProgressView("Loading preview...")
                        Spacer()
                    } else if let imageData = previewData, obj.key.hasSuffix(".jpg") || obj.key.hasSuffix(".png") {
                        if let nsImage = NSImage(data: imageData) {
                            ScrollView {
                                Image(nsImage: nsImage)
                                    .resizable()
                                    .aspectRatio(contentMode: .fit)
                                    .cornerRadius(8)
                                    .padding()
                            }
                        }
                    } else if let text = previewText {
                        ScrollView {
                            Text(text)
                                .font(.system(.body, design: .monospaced))
                                .textSelection(.enabled)
                                .padding()
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .background(Color(.textBackgroundColor))
                    } else {
                        Spacer()
                        Image(systemName: "doc")
                            .font(.system(size: 48))
                            .foregroundColor(.secondary)
                        Text("Preview not available")
                            .foregroundColor(.secondary)
                        Spacer()
                    }
                } else {
                    Spacer()
                    Image(systemName: "eye")
                        .font(.system(size: 48))
                        .foregroundColor(.secondary)
                    Text("Select a file to preview")
                        .foregroundColor(.secondary)
                    Spacer()
                }
            }
            .frame(minWidth: 400)
        }
        .onAppear {
            currentPath = selectedBucket.defaultPrefix
            Task { await loadObjects() }
        }
    }
    
    struct PathComponent: Identifiable {
        let id: String
        let name: String
        let path: String
        
        init(name: String, path: String) {
            self.id = path
            self.name = name
            self.path = path
        }
    }
    
    private var pathComponents: [PathComponent] {
        var components: [PathComponent] = []
        let parts = currentPath.components(separatedBy: "/").filter { !$0.isEmpty }
        var accumulated = ""
        
        for part in parts {
            accumulated += part + "/"
            components.append(PathComponent(name: part, path: accumulated))
        }
        
        return components
    }
    
    private func folderName(from path: String) -> String {
        let trimmed = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return trimmed.components(separatedBy: "/").last ?? path
    }
    
    private func iconForFile(_ key: String) -> String {
        if key.hasSuffix(".jpg") || key.hasSuffix(".png") {
            return "photo"
        } else if key.hasSuffix(".txt") {
            return "doc.text"
        } else if key.hasSuffix(".json") {
            return "curlybraces"
        }
        return "doc"
    }
    
    private func colorForFile(_ key: String) -> Color {
        if key.hasSuffix(".jpg") || key.hasSuffix(".png") {
            return .green
        } else if key.hasSuffix(".txt") {
            return .blue
        }
        return .gray
    }
    
    private func loadObjects() async {
        guard let client = client else {
            errorMessage = "Spaces not configured"
            return
        }
        
        isLoading = true
        errorMessage = nil
        selectedObject = nil
        previewData = nil
        previewText = nil
        
        do {
            let result = try await client.listObjects(
                bucket: selectedBucket.bucketName,
                prefix: currentPath,
                maxKeys: 200
            )
            
            await MainActor.run {
                self.folders = result.folders
                self.objects = result.objects.sorted { ($0.lastModified ?? .distantPast) > ($1.lastModified ?? .distantPast) }
                self.isLoading = false
            }
        } catch {
            await MainActor.run {
                self.errorMessage = error.localizedDescription
                self.isLoading = false
            }
        }
    }
    
    private func loadPreview(for obj: SpacesClient.SpacesObject) async {
        guard let client = client else { return }
        
        await MainActor.run {
            isLoading = true
            previewData = nil
            previewText = nil
        }
        
        do {
            let data = try await client.downloadObject(
                bucket: selectedBucket.bucketName,
                key: obj.key
            )
            
            await MainActor.run {
                if obj.key.hasSuffix(".jpg") || obj.key.hasSuffix(".png") {
                    self.previewData = data
                } else if obj.key.hasSuffix(".txt") || obj.key.hasSuffix(".json") {
                    self.previewText = String(data: data, encoding: .utf8)
                }
                self.isLoading = false
            }
        } catch {
            await MainActor.run {
                self.previewText = "Error loading preview: \(error.localizedDescription)"
                self.isLoading = false
            }
        }
    }
}

#Preview {
    SpacesBrowserView()
        .frame(width: 900, height: 600)
}

