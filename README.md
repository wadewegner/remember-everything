## Remember Everything (macOS MVP)

### Prereqs
- macOS 14+ (Sonoma or newer)
- Xcode (full), select CLI tools:
  ```bash
  sudo xcode-select -s "/Applications/Xcode.app/Contents/Developer"
  sudo xcodebuild -license accept
  sudo xcodebuild -runFirstLaunch
  ```
- XcodeGen:
  ```bash
  brew install xcodegen
  ```
- Ollama (for local multimodal LLM):
  ```bash
  # Install Ollama
  brew install ollama
  
  # Start Ollama service (run in background or separate terminal)
  ollama serve
  
      # In a new terminal, pull the multimodal vision model (minicpm-v4.5 is the default)
      ollama pull openbmb/minicpm-v4.5
      
      # Verify the model is available
      ollama list
      ```
      
      **Note**: The app uses `openbmb/minicpm-v4.5` by default, which is an efficient multimodal vision-language model that can analyze screenshots to extract context (application name, activity, window titles, URLs, etc.). You can configure a different model in `config.json` if needed. Other compatible vision models include `gemma3:4b`, `gemma3:12b`, `llava:13b`, `llava:7b`, `bakllava`, etc. **Important:** Not all models support images - ensure any model you use supports multimodal/vision capabilities.

### Debug: quick build and run
```bash
/Users/wadewegner/Projects/Github/me/remember-everything-ai/build_macos.sh
```
- App launches headlessly. Debug app path:
  `/Users/wadewegner/Projects/Github/me/remember-everything-ai/.derived/macos/Build/Products/Debug/RememberEverything.app`

### Release: build, install to /Applications, launch
```bash
cd /Users/wadewegner/Projects/Github/me/remember-everything-ai/macos
xcodegen generate
xcodebuild -project RememberEverything.xcodeproj -scheme RememberEverything -configuration Release -derivedDataPath ../.derived/macos-release
cp -R ../.derived/macos-release/Build/Products/Release/RememberEverything.app /Applications/RememberEverything.app
```
Verify bundle id:
```bash
defaults read /Applications/RememberEverything.app/Contents/Info CFBundleIdentifier
# expect: com.wadewegner.remembereverything
```
Launch:
```bash
open -a /Applications/RememberEverything.app
```

### Screen Recording Permission

**On First Launch:**
The app will automatically:
1. Attempt to trigger the macOS Screen Recording permission prompt
2. If the prompt appears, click **"Open System Settings"** (or "Allow")
3. System Settings will open automatically to the Screen Recording page
4. Toggle **ON** the switch next to `RememberEverything`
5. Relaunch the app

**Manual Permission Setup:**
If the app doesn't appear in the list, you can add it manually:
```bash
# Open System Settings to Screen Recording page
open "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
```
- Click the **`+`** button
- Navigate to and select:
  - `/Applications/RememberEverything.app` (Release build - recommended)
  - OR Debug build: `[project-root]/.derived/macos/Build/Products/Debug/RememberEverything.app`
- Toggle the switch **ON**
- Quit and relaunch the app

**Troubleshooting:**
If permission is denied or not working:
```bash
# Reset the permission to trigger a fresh prompt
tccutil reset ScreenCapture com.wadewegner.remembereverything
# Then relaunch the app
killall RememberEverything
open -a /Applications/RememberEverything.app
```

### Verify Logs and Status

**Check if the app is running:**
```bash
pgrep -lf RememberEverything
```

**View debug logs (most useful):**
```bash
# Watch logs in real-time
tail -f /tmp/RememberEverything-debug.log

# Or view recent logs
tail -50 /tmp/RememberEverything-debug.log
```

**System logs (OSLog):**
```bash
# Watch all app activity
log stream --predicate 'process == "RememberEverything"' --info --style syslog

# Filter for specific categories
log stream --predicate 'process == "RememberEverything"' --info --style syslog | grep -E '\[Permissions\]|\[Scheduler\]|\[App\]'
```

**Expected log output when permission is granted:**
```
[Permissions] ✓ Screen Recording permission already granted
[App] ✓ Screen Recording permission granted - app ready to capture
[Scheduler] started @ 10s
[Scheduler] tick
```

**Expected log output when permission is denied:**
```
[Permissions] ⚠️ Screen Recording permission not granted
[Permissions] → Please enable Screen Recording in System Settings
[App] ⚠️ Screen Recording permission not granted - app will not capture screenshots
[App] → The scheduler will continue running, but captures will fail until permission is granted
```

### Configuration

The app looks for a configuration file at:
```
~/Library/Application Support/RememberEverything/config.json
```

To customize settings, create this file based on the example:
```bash
mkdir -p ~/Library/Application\ Support/RememberEverything
cp macos/Config/config.example.json ~/Library/Application\ Support/RememberEverything/config.json
```

Then edit `~/Library/Application Support/RememberEverything/config.json` to customize:

**Key Settings:**
- `captureIntervalSeconds`: How often to capture screenshots (default: 10 seconds)
- `dataDirectory`: Where to store images and text files (default: `~/RememberEverything/data`)
- `ollama.baseURL`: Ollama API endpoint (default: `http://localhost:11434`)
- `ollama.model`: The multimodal model to use for context extraction (default: `openbmb/minicpm-v4.5:latest`)
  - Other options: `gemma3:4b`, `gemma3:12b`, `llava:13b`, `llava:7b`, `bakllava`, or any Ollama vision model
  - **Important:** Ensure the model supports multimodal/vision capabilities (not all models do)
- `spaces.*`: DigitalOcean Spaces credentials (used in later tasks for upload)

**Example config.json:**
```json
{
  "captureIntervalSeconds": 10,
  "dataDirectory": "~/RememberEverything/data",
  "ollama": {
    "baseURL": "http://localhost:11434",
    "model": "openbmb/minicpm-v4.5:latest"
  },
  "spaces": {
    "endpoint": "https://nyc3.digitaloceanspaces.com",
    "region": "nyc3",
    "bucket": "your-bucket-name",
    "accessKeyId": "DO000000000000000000",
    "secretAccessKey": "your-secret"
  }
}
```

After changing the config, restart the app for changes to take effect.

### Run at login (LaunchAgent)
Install (prefers Release in /Applications, else builds Debug):
```bash
/Users/wadewegner/Projects/Github/me/remember-everything-ai/scripts/install_launch_agent.sh
```
Uninstall:
```bash
/Users/wadewegner/Projects/Github/me/remember-everything-ai/scripts/uninstall_launch_agent.sh
```


