import SwiftUI
import AppKit

struct DashboardView: View {
    @ObservedObject private var captureState = CaptureState.shared
    @State private var selectedLogText: String = ""
    
    var body: some View {
        VStack(spacing: 0) {
            // Activity log
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Activity Log")
                        .font(.headline)
                    
                    Spacer()
                    
                    Button(action: copyLogToClipboard) {
                        HStack(spacing: 4) {
                            Image(systemName: "doc.on.doc")
                            Text("Copy")
                        }
                        .font(.caption)
                    }
                    .buttonStyle(.bordered)
                    .help("Copy entire log to clipboard")
                    
                    Button(action: {
                        captureState.activityLog.removeAll()
                    }) {
                        Text("Clear")
                            .font(.caption)
                    }
                    .buttonStyle(.link)
                }
                
                if captureState.activityLog.isEmpty {
                    VStack {
                        Spacer()
                        HStack {
                            Spacer()
                            VStack(spacing: 8) {
                                Image(systemName: "text.alignleft")
                                    .font(.largeTitle)
                                    .foregroundColor(.secondary)
                                Text("No activity yet")
                                    .foregroundColor(.secondary)
                                if !captureState.isRunning {
                                    Text("Press Start to begin capturing")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                            Spacer()
                        }
                        Spacer()
                    }
                } else {
                    // Use a TextEditor for full text selection capability
                    TextEditor(text: .constant(formattedLog))
                        .font(.system(.caption, design: .monospaced))
                        .scrollContentBackground(.hidden)
                        .background(Color(.textBackgroundColor))
                        .cornerRadius(8)
                }
            }
        }
    }
    
    /// Formats all log entries into a single string
    private var formattedLog: String {
        captureState.activityLog.map { entry in
            let icon = iconForType(entry.type)
            let time = Self.timeFormatter.string(from: entry.timestamp)
            return "\(icon) \(time)  \(entry.message)"
        }.joined(separator: "\n")
    }
    
    private func iconForType(_ type: ActivityLogEntry.LogType) -> String {
        switch type {
        case .info: return "ℹ️"
        case .success: return "✅"
        case .warning: return "⚠️"
        case .error: return "❌"
        }
    }
    
    private func copyLogToClipboard() {
        let text = formattedLog
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
    
    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()
}

#Preview {
    DashboardView()
        .frame(width: 700, height: 400)
}
