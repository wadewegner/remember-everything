import SwiftUI

struct QueueView: View {
    @ObservedObject private var captureState = CaptureState.shared
    
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Queue status header
            HStack {
                Text("Upload Queue")
                    .font(.headline)
                
                Spacer()
                
                Button(action: {
                    captureState.refreshPendingUploads()
                }) {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("Refresh queue")
            }
            
            // Queue stats
            HStack(spacing: 24) {
                QueueStatCard(
                    title: "Pending",
                    value: "\(captureState.pendingUploads.count)",
                    icon: "clock.arrow.circlepath",
                    color: .orange
                )
                
                QueueStatCard(
                    title: "Uploaded",
                    value: "\(captureState.stats.uploadsCompleted)",
                    icon: "checkmark.circle",
                    color: .green
                )
                
                QueueStatCard(
                    title: "Failed",
                    value: "\(captureState.stats.uploadsFailed)",
                    icon: "xmark.circle",
                    color: .red
                )
            }
            
            Divider()
            
            // Pending uploads list
            if captureState.pendingUploads.isEmpty {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        VStack(spacing: 8) {
                            Image(systemName: "checkmark.circle")
                                .font(.largeTitle)
                                .foregroundColor(.green)
                            Text("Queue is empty")
                                .foregroundColor(.secondary)
                            Text("All uploads have been completed")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                    }
                    Spacer()
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Pending Uploads")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    
                    List(captureState.pendingUploads) { upload in
                        PendingUploadRow(upload: upload)
                    }
                    .listStyle(.bordered)
                }
            }
            
            // Valkey connection info
            Divider()
            
            VStack(alignment: .leading, spacing: 8) {
                Text("Message Queue (Valkey)")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                
                if captureState.config.isValkeyConfigured {
                    HStack(spacing: 16) {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(Color.green)
                                .frame(width: 8, height: 8)
                            Text("Connected")
                                .font(.caption)
                        }
                        
                        if let host = captureState.config.valkey?.host {
                            Text(host)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundColor(.secondary)
                        }
                        
                        if let listName = captureState.config.valkey?.listName {
                            Text("List: \(listName)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                } else {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(Color.gray)
                            .frame(width: 8, height: 8)
                        Text("Not configured")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
    }
}

struct QueueStatCard: View {
    let title: String
    let value: String
    let icon: String
    let color: Color
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: icon)
                    .foregroundColor(color)
                Spacer()
            }
            
            Text(value)
                .font(.system(size: 32, weight: .bold, design: .rounded))
            
            Text(title)
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding()
        .frame(minWidth: 120)
        .background(Color(.controlBackgroundColor))
        .cornerRadius(12)
    }
}

struct PendingUploadRow: View {
    let upload: CaptureState.PendingUploadInfo
    
    var body: some View {
        HStack {
            Image(systemName: "arrow.up.circle")
                .foregroundColor(.orange)
            
            VStack(alignment: .leading, spacing: 2) {
                Text(upload.spacesKey)
                    .font(.system(.caption, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                
                if let error = upload.lastError {
                    Text(error)
                        .font(.caption2)
                        .foregroundColor(.red)
                        .lineLimit(1)
                }
            }
            
            Spacer()
            
            Text("Attempt \(upload.attempts)")
                .font(.caption)
                .foregroundColor(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(Color(.controlBackgroundColor))
                .cornerRadius(4)
        }
        .padding(.vertical, 2)
    }
}

#Preview {
    QueueView()
        .frame(width: 700, height: 500)
}

