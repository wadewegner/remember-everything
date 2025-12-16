import Foundation
import CoreGraphics
import OSLog

/// Represents metadata about a display that should be captured
struct DisplayInfo {
    let id: CGDirectDisplayID
    let bounds: CGRect
    let name: String
    let isMain: Bool
    
    var width: Int { Int(bounds.width) }
    var height: Int { Int(bounds.height) }
}

/// Enumerates visible/active displays, filtering out hidden, mirrored, or asleep displays
final class DisplayEnumerator {
    
    /// Returns all online, active displays that should be captured
    /// - Returns: Array of DisplayInfo for displays that are visible and active
    static func enumerateActiveDisplays() -> [DisplayInfo] {
        var displayInfos: [DisplayInfo] = []
        
        // Get all online displays (max 32 displays)
        var displayCount: UInt32 = 0
        var onlineDisplays = [CGDirectDisplayID](repeating: 0, count: 32)
        
        let result = CGGetOnlineDisplayList(UInt32(onlineDisplays.count), &onlineDisplays, &displayCount)
        
        guard result == .success else {
            Log.capture.error("Failed to get online display list: \(result.rawValue, privacy: .public)")
            NSLog("[DisplayEnumerator] ✗ Failed to get online display list: %d", result.rawValue)
            FileLogger.log("[DisplayEnumerator] ✗ Failed to get online display list: \(result.rawValue)")
            return []
        }
        
        Log.capture.info("Found \(displayCount, privacy: .public) online displays")
        NSLog("[DisplayEnumerator] Found %d online displays", displayCount)
        FileLogger.log("[DisplayEnumerator] Found \(displayCount) online displays")
        
        // Filter and collect display info
        for i in 0..<Int(displayCount) {
            let displayID = onlineDisplays[i]
            
            // Skip if display is asleep
            if CGDisplayIsAsleep(displayID) != 0 {
                Log.capture.info("Skipping display \(displayID, privacy: .public) - asleep")
                FileLogger.log("[DisplayEnumerator] Skipping display \(displayID) - asleep")
                continue
            }
            
            // Skip if display is mirroring another display
            let mirrorSource = CGDisplayMirrorsDisplay(displayID)
            if mirrorSource != kCGNullDirectDisplay {
                Log.capture.info("Skipping display \(displayID, privacy: .public) - mirrors display \(mirrorSource, privacy: .public)")
                FileLogger.log("[DisplayEnumerator] Skipping display \(displayID) - mirrors display \(mirrorSource)")
                continue
            }
            
            // Skip if display is not active
            if CGDisplayIsActive(displayID) == 0 {
                Log.capture.info("Skipping display \(displayID, privacy: .public) - not active")
                FileLogger.log("[DisplayEnumerator] Skipping display \(displayID) - not active")
                continue
            }
            
            // Get display bounds
            let bounds = CGDisplayBounds(displayID)
            
            // Check if this is the main display
            let isMain = CGDisplayIsMain(displayID) != 0
            
            // Get display name (best effort)
            let name = getDisplayName(for: displayID, isMain: isMain)
            
            let info = DisplayInfo(
                id: displayID,
                bounds: bounds,
                name: name,
                isMain: isMain
            )
            
            displayInfos.append(info)
            
            Log.capture.info("Active display: id=\(displayID, privacy: .public) name=\"\(name, privacy: .public)\" bounds=\(Int(bounds.width), privacy: .public)x\(Int(bounds.height), privacy: .public) main=\(isMain, privacy: .public)")
            NSLog("[DisplayEnumerator] ✓ Active display: id=%d name=\"%@\" bounds=%dx%d main=%@", displayID, name, Int(bounds.width), Int(bounds.height), isMain ? "true" : "false")
            FileLogger.log("[DisplayEnumerator] ✓ Active display: id=\(displayID) name=\"\(name)\" bounds=\(Int(bounds.width))x\(Int(bounds.height)) main=\(isMain)")
        }
        
        if displayInfos.isEmpty {
            Log.capture.warning("No active displays found to capture")
            NSLog("[DisplayEnumerator] ⚠️ No active displays found to capture")
            FileLogger.log("[DisplayEnumerator] ⚠️ No active displays found to capture")
        } else {
            NSLog("[DisplayEnumerator] ✓ Enumerated %d active displays for capture", displayInfos.count)
            FileLogger.log("[DisplayEnumerator] ✓ Enumerated \(displayInfos.count) active displays for capture")
        }
        
        return displayInfos
    }
    
    /// Attempts to get a human-readable name for a display
    private static func getDisplayName(for displayID: CGDirectDisplayID, isMain: Bool) -> String {
        // For the main display, use a simple name
        if isMain {
            return "main"
        }
        
        // For other displays, we could potentially use IOKit to get more detailed info,
        // but for the MVP we'll just use a simple numeric identifier
        // The display ID itself is stable across reboots for built-in displays
        return "display-\(displayID)"
    }
}





