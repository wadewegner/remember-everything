import SwiftUI

struct ContentView: View {
    @StateObject private var captureState = CaptureState.shared
    @State private var selectedTab = 0
    
    var body: some View {
        VStack(spacing: 0) {
            // Header with controls
            HeaderView()
                .padding()
                .background(Color(.windowBackgroundColor))
            
            Divider()
            
            // Tab content
            TabView(selection: $selectedTab) {
                DashboardView()
                    .tabItem {
                        Label("Dashboard", systemImage: "gauge")
                    }
                    .tag(0)
                
                FilesView()
                    .tabItem {
                        Label("Local Files", systemImage: "folder")
                    }
                    .tag(1)
                
                SpacesBrowserView()
                    .tabItem {
                        Label("Cloud Storage", systemImage: "cloud")
                    }
                    .tag(2)
                
                QueueView()
                    .tabItem {
                        Label("Queue", systemImage: "arrow.up.arrow.down")
                    }
                    .tag(3)
                
                ConfigurationView()
                    .tabItem {
                        Label("Configuration", systemImage: "gear")
                    }
                    .tag(4)
            }
            .padding()
        }
        .frame(minWidth: 800, minHeight: 600)
        .onAppear {
            captureState.startAutoRefresh()
        }
        .onDisappear {
            captureState.stopAutoRefresh()
        }
    }
}

struct HeaderView: View {
    @ObservedObject private var captureState = CaptureState.shared
    
    var body: some View {
        HStack {
            // App icon and title
            HStack(spacing: 12) {
                Image(systemName: "camera.viewfinder")
                    .font(.system(size: 32))
                    .foregroundColor(.accentColor)
                
                VStack(alignment: .leading, spacing: 2) {
                    Text("Remember Everything")
                        .font(.headline)
                    
                    HStack(spacing: 4) {
                        Circle()
                            .fill(captureState.isRunning ? Color.green : Color.gray)
                            .frame(width: 8, height: 8)
                        Text(captureState.isRunning ? "Running" : "Stopped")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
            
            Spacer()
            
            // Stats summary
            if captureState.isRunning, let startTime = captureState.stats.sessionStartTime {
                HStack(spacing: 16) {
                    StatBadge(
                        label: "Captures",
                        value: "\(captureState.stats.totalCaptures)",
                        icon: "camera.fill"
                    )
                    
                    StatBadge(
                        label: "Skipped",
                        value: "\(captureState.stats.capturesSkipped)",
                        icon: "arrow.uturn.right"
                    )
                    
                    StatBadge(
                        label: "Uploaded",
                        value: "\(captureState.stats.uploadsCompleted)",
                        icon: "arrow.up.circle.fill"
                    )
                    
                    StatBadge(
                        label: "Uptime",
                        value: formatUptime(from: startTime),
                        icon: "clock"
                    )
                }
                .padding(.horizontal)
            }
            
            // Start/Stop button
            Button(action: {
                NotificationCenter.default.post(
                    name: captureState.isRunning ? .stopCapture : .startCapture,
                    object: nil
                )
            }) {
                HStack {
                    Image(systemName: captureState.isRunning ? "stop.fill" : "play.fill")
                    Text(captureState.isRunning ? "Stop" : "Start")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(captureState.isRunning ? Color.red : Color.green)
                .foregroundColor(.white)
                .cornerRadius(8)
            }
            .buttonStyle(.plain)
        }
    }
    
    private func formatUptime(from startTime: Date) -> String {
        let interval = Date().timeIntervalSince(startTime)
        let hours = Int(interval) / 3600
        let minutes = (Int(interval) % 3600) / 60
        let seconds = Int(interval) % 60
        
        if hours > 0 {
            return String(format: "%dh %02dm", hours, minutes)
        } else if minutes > 0 {
            return String(format: "%dm %02ds", minutes, seconds)
        } else {
            return String(format: "%ds", seconds)
        }
    }
}

struct StatBadge: View {
    let label: String
    let value: String
    let icon: String
    
    var body: some View {
        VStack(spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.caption)
                Text(value)
                    .font(.headline)
            }
            Text(label)
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color(.controlBackgroundColor))
        .cornerRadius(6)
    }
}

// Notification names for capture control
extension Notification.Name {
    static let startCapture = Notification.Name("startCapture")
    static let stopCapture = Notification.Name("stopCapture")
}

#Preview {
    ContentView()
}

