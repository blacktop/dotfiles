# Justfile Build Commands

CLI build commands for iOS/macOS development using `just`.

## Installation

```bash
brew install just
```

## Project Structure

```
project-root/
├── justfile          # Main entry, loads modules
├── ios.just          # iOS/watchOS commands (mod ios)
├── macos.just        # macOS commands (mod macos)
└── Apps/
    └── MyApp/
        └── project.yml
```

## Main justfile

```just
# Load submodules
mod ios
mod macos

# Swift Package commands
build:
    swift build

test:
    swift test

clean:
    swift package clean
    rm -rf .build
```

## iOS Module (ios.just)

Copy [ios.just](../assets/templates/ios.just) and set its project variables. It has
recipes to build, boot a simulator, install, launch, deploy to a device, make a
release build, and set up credentials and the Zed LSP.

## devicectl Reference (iOS 17+)

`xcrun devicectl` replaces `ios-deploy` for modern device management:

```bash
# List devices
xcrun devicectl list devices

# Install app
xcrun devicectl device install app --device <UDID> /path/to/App.app

# Launch app
xcrun devicectl device process launch --device <UDID> com.example.app

# Uninstall app
xcrun devicectl device uninstall app --device <UDID> com.example.app
```

## Common Patterns

**Specific simulator by UDID:**
```just
iphone_sim := "YOUR_SIMULATOR_UDID"
```

**Variable destinations:**
```just
build-iphone:
    xcodebuild ... -destination 'platform=iOS Simulator,name=iPhone 16 Pro'

build-ipad:
    xcodebuild ... -destination 'platform=iOS Simulator,name=iPad Pro 13-inch'
```

**Parallel builds:**
```just
build-all: (build-iphone) (build-watch)
```
