# lookin-cli

CLI view hierarchy inspector for iOS apps. Connects to [LookinServer](https://github.com/QMUI/LookinServer) SDK running in your app and dumps the full view tree to the terminal.

Built for debugging iOS view hierarchies from the command line — useful for CI pipelines, AI coding agents, SSH sessions, or anyone who prefers terminal over GUI.

## Quick Start

```bash
# Build
swift build

# Run (simulator)
.build/debug/lookin-cli

# Run (USB device)
.build/debug/lookin-cli --device
```

## Prerequisites

Your iOS app must integrate LookinServer SDK. Add it via SPM:

```
https://github.com/QMUI/LookinServer
```

LookinServer listens on TCP ports 47164–47169 (simulator) or 47175–47179 (USB device).

## Usage

```
lookin-cli [options]

OPTIONS:
  --device         Connect to USB device (default: simulator)
  --host=IP        Target host (default: 127.0.0.1)
  --filter=TEXT    Only show branches containing TEXT in class name
  --depth=N        Limit tree depth to N levels
  --json           Output as JSON instead of tree
  --raw            Dump raw hierarchy data (debug)
  --no-color       Disable ANSI color output
  -v, --verbose    Show connection details
  -h, --help       Show this help
```

## Examples

### Tree output (default)

```
=== MyApp ===
iPhone 16 Pro, iOS 18.4

UIWindow (0,0 393x852)
├─ UITransitionView (0,0 393x852)
│  └─ UIDropShadowView (0,0 393x852)
│     └─ UILayoutContainerView (0,0 393x852)
│        ├─ UINavigationTransitionView (0,0 393x852)
│        │  └─ UIViewControllerWrapperView (0,0 393x852)
│        │     └─ MyViewController.view (0,0 393x852)
│        │        ├─ CanvasView (0,44 393x764) [id="mainCanvas"]
│        │        └─ ToolbarView (0,808 393x44)
│        └─ UINavigationBar (0,0 393x44)
```

### Filtered output

```bash
# Only show branches containing "Canvas"
lookin-cli --filter=Canvas
```

### JSON output

```bash
# Machine-readable, great for piping to jq
lookin-cli --json | jq '.windows[0].subviews | length'
```

### Depth-limited

```bash
# First 3 levels only
lookin-cli --depth=3
```

## How It Works

1. Scans LookinServer TCP ports to find a connected app
2. Sends a hierarchy request (protocol type 202)
3. Receives NSKeyedArchiver-encoded `LookinHierarchyInfo`
4. Deserializes and formats the view tree

The protocol is the same one used by the [Lookin](https://lookin.work) macOS app.

## Building from Source

Requires macOS 13+ and Swift 5.9+.

```bash
swift build -c release
# Binary at .build/release/lookin-cli
```

## Credits

- [LookinServer](https://github.com/QMUI/LookinServer) by QMUI Team — the `Sources/LookinShared` directory contains shared protocol/model files from the LookinServer project.
- [Lookin](https://lookin.work) — the original macOS GUI inspector this CLI is based on.

## License

MIT License. See [LICENSE](LICENSE).

The `LookinShared` source files are from [LookinServer](https://github.com/QMUI/LookinServer) and are subject to their own license terms (GPL-3.0).
