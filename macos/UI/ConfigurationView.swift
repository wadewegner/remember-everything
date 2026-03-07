import SwiftUI

struct ConfigurationView: View {
    @ObservedObject private var captureState = CaptureState.shared
    
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                // Capture Settings
                ConfigSection(title: "Capture Settings", icon: "camera") {
                    ConfigRow(
                        label: "Capture Interval",
                        value: "\(captureState.config.captureIntervalSeconds) seconds"
                    )
                    
                    ConfigRow(
                        label: "Change Threshold",
                        value: String(format: "%.1f%%", captureState.config.changeThresholdPercent)
                    )
                    
                    ConfigRow(
                        label: "Data Directory",
                        value: captureState.config.dataDirectory
                    )
                }
                
                // Spaces Settings
                ConfigSection(title: "DigitalOcean Spaces", icon: "cloud") {
                    if captureState.config.isUploadEnabled {
                        ConfigRow(
                            label: "Endpoint",
                            value: captureState.config.spaces.endpoint ?? "Not set"
                        )
                        
                        ConfigRow(
                            label: "Region",
                            value: captureState.config.spaces.region ?? "Not set"
                        )
                        
                        ConfigRow(
                            label: "Bucket",
                            value: captureState.config.spaces.bucket ?? "Not set"
                        )
                        
                        ConfigRow(
                            label: "Access Key",
                            value: maskedValue(captureState.config.spaces.accessKeyId)
                        )
                        
                        ConfigRow(
                            label: "Upload Enabled",
                            value: "Yes",
                            valueColor: .green
                        )
                    } else {
                        ConfigRow(
                            label: "Upload Enabled",
                            value: "No",
                            valueColor: .secondary
                        )
                    }
                }
                
                // Valkey Settings
                ConfigSection(title: "Valkey Queue", icon: "arrow.left.arrow.right") {
                    if captureState.config.isValkeyConfigured {
                        ConfigRow(
                            label: "Host",
                            value: captureState.config.valkey?.host ?? "Not set"
                        )
                        
                        ConfigRow(
                            label: "Port",
                            value: captureState.config.valkey?.port.map { "\($0)" } ?? "Not set"
                        )
                        
                        ConfigRow(
                            label: "TLS",
                            value: captureState.config.valkey?.tls == true ? "Enabled" : "Disabled"
                        )
                        
                        ConfigRow(
                            label: "List Name",
                            value: captureState.config.valkey?.listName ?? "Not set"
                        )
                        
                        ConfigRow(
                            label: "Status",
                            value: "Configured",
                            valueColor: .green
                        )
                    } else {
                        ConfigRow(
                            label: "Status",
                            value: "Not configured",
                            valueColor: .secondary
                        )
                    }
                }
                
                // Config file location
                Divider()
                
                VStack(alignment: .leading, spacing: 4) {
                    Text("Configuration File")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    Text("~/Library/Application Support/RememberEverything/config.json")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundColor(.secondary)
                        .textSelection(.enabled)
                    
                    Text("Edit this file and restart the app to apply changes.")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            .padding()
        }
    }
    
    private func maskedValue(_ value: String?) -> String {
        guard let value = value, !value.isEmpty else { return "Not set" }
        let prefix = String(value.prefix(4))
        return prefix + "••••••••"
    }
}

struct ConfigSection<Content: View>: View {
    let title: String
    let icon: String
    @ViewBuilder let content: Content
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: icon)
                    .foregroundColor(.accentColor)
                Text(title)
                    .font(.headline)
            }
            
            VStack(spacing: 1) {
                content
            }
            .background(Color(.controlBackgroundColor))
            .cornerRadius(8)
        }
    }
}

struct ConfigRow: View {
    let label: String
    let value: String
    var valueColor: Color = .primary
    
    var body: some View {
        HStack {
            Text(label)
                .foregroundColor(.secondary)
            Spacer()
            Text(value)
                .font(.system(.body, design: .monospaced))
                .foregroundColor(valueColor)
                .textSelection(.enabled)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(.textBackgroundColor))
    }
}

#Preview {
    ConfigurationView()
        .frame(width: 700, height: 600)
}



