import Foundation
import LookinShared

// MARK: - Lookin Protocol Constants

private enum LookinProtocol {
    static let frameHeaderSize = 16
    static let frameVersion: UInt32 = 1
    static let requestTypeHierarchy: UInt32 = 202
    static let simulatorPorts: [UInt16] = Array(47164...47169)
    static let devicePorts: [UInt16] = Array(47175...47179)
    static let timeout: TimeInterval = 8.0
}

// MARK: - ANSI Colors

private enum ANSI {
    static let reset   = "\u{1B}[0m"
    static let bold    = "\u{1B}[1m"
    static let dim     = "\u{1B}[2m"
    static let cyan    = "\u{1B}[36m"
    static let yellow  = "\u{1B}[33m"
    static let red     = "\u{1B}[31m"
    static let green   = "\u{1B}[32m"
    static let magenta = "\u{1B}[35m"
    static let gray    = "\u{1B}[90m"

    static var enabled = true

    static func wrap(_ text: String, _ code: String) -> String {
        enabled ? "\(code)\(text)\(reset)" : text
    }
}

// MARK: - CLI Options

private struct CLIOptions {
    var host = "127.0.0.1"
    var useDevice = false
    var filter: String?
    var maxDepth: Int?
    var rawMode = false
    var jsonMode = false
    var noColor = false
    var showHelp = false
    var verbose = false

    static func parse(_ args: [String]) -> CLIOptions {
        var opts = CLIOptions()
        for arg in args.dropFirst() {
            switch arg {
            case "--device":       opts.useDevice = true
            case "--raw":          opts.rawMode = true
            case "--json":         opts.jsonMode = true
            case "--no-color":     opts.noColor = true
            case "--verbose", "-v": opts.verbose = true
            case "--help", "-h":   opts.showHelp = true
            default:
                if arg.hasPrefix("--filter=") {
                    opts.filter = String(arg.dropFirst("--filter=".count))
                } else if arg.hasPrefix("--depth=") {
                    opts.maxDepth = Int(arg.dropFirst("--depth=".count))
                } else if arg.hasPrefix("--host=") {
                    opts.host = String(arg.dropFirst("--host=".count))
                }
            }
        }
        return opts
    }
}

// MARK: - Frame

private struct PTFrame {
    var version: UInt32
    var type: UInt32
    var tag: UInt32
    var payloadSize: UInt32

    var headerData: Data {
        var data = Data(capacity: 16)
        var v = version.bigEndian
        var t = type.bigEndian
        var g = tag.bigEndian
        var p = payloadSize.bigEndian
        data.append(Data(bytes: &v, count: 4))
        data.append(Data(bytes: &t, count: 4))
        data.append(Data(bytes: &g, count: 4))
        data.append(Data(bytes: &p, count: 4))
        return data
    }

    static func parse(from data: Data) -> PTFrame? {
        guard data.count >= 16 else { return nil }
        let v = data.subdata(in: 0..<4).withUnsafeBytes { $0.load(as: UInt32.self).bigEndian }
        let t = data.subdata(in: 4..<8).withUnsafeBytes { $0.load(as: UInt32.self).bigEndian }
        let g = data.subdata(in: 8..<12).withUnsafeBytes { $0.load(as: UInt32.self).bigEndian }
        let p = data.subdata(in: 12..<16).withUnsafeBytes { $0.load(as: UInt32.self).bigEndian }
        return PTFrame(version: v, type: t, tag: g, payloadSize: p)
    }
}

// MARK: - TCP Connection

private func connectToLookinServer(host: String, ports: [UInt16], verbose: Bool) -> (InputStream, OutputStream, UInt16)? {
    for port in ports {
        var inputStream: InputStream?
        var outputStream: OutputStream?
        Stream.getStreamsToHost(withName: host, port: Int(port), inputStream: &inputStream, outputStream: &outputStream)
        guard let input = inputStream, let output = outputStream else { continue }

        input.open()
        output.open()

        let deadline = Date().addingTimeInterval(0.5)
        while output.streamStatus == .opening, Date() < deadline {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }

        if output.streamStatus == .open {
            if verbose { fputs("Connected on port \(port)\n", stderr) }
            return (input, output, port)
        }

        input.close()
        output.close()
    }
    return nil
}

private func sendFrame(_ frame: PTFrame, payload: Data?, via output: OutputStream) {
    let header = frame.headerData
    header.withUnsafeBytes { ptr in
        _ = output.write(ptr.bindMemory(to: UInt8.self).baseAddress!, maxLength: header.count)
    }
    if let payload, !payload.isEmpty {
        payload.withUnsafeBytes { ptr in
            _ = output.write(ptr.bindMemory(to: UInt8.self).baseAddress!, maxLength: payload.count)
        }
    }
}

private func readExactly(_ count: Int, from input: InputStream, timeout: TimeInterval) -> Data? {
    var buffer = Data(capacity: count)
    let deadline = Date().addingTimeInterval(timeout)
    while buffer.count < count, Date() < deadline {
        if input.hasBytesAvailable {
            var chunk = [UInt8](repeating: 0, count: min(count - buffer.count, 65536))
            let read = input.read(&chunk, maxLength: chunk.count)
            if read > 0 {
                buffer.append(contentsOf: chunk[0..<read])
            } else if read < 0 {
                return nil
            }
        } else {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
        }
    }
    return buffer.count == count ? buffer : nil
}

// MARK: - Hierarchy Formatting (Tree)

private func formatDisplayItem(
    _ item: LookinDisplayItem,
    depth: Int = 0,
    maxDepth: Int?,
    filter: String?,
    isLast: Bool = true,
    prefix: String = ""
) -> String? {
    if let maxDepth, depth > maxDepth { return nil }

    let className = item.viewObject?.classChainList?.first
        ?? item.layerObject?.classChainList?.first
        ?? item.customDisplayTitle
        ?? "?"
    let frame = item.frame
    let frameStr = "(\(Int(frame.origin.x)),\(Int(frame.origin.y)) \(Int(frame.size.width))x\(Int(frame.size.height)))"

    var flags: [String] = []
    if item.isHidden { flags.append(ANSI.wrap("HIDDEN", ANSI.red)) }
    if item.alpha < 1.0 { flags.append(ANSI.wrap("a=\(String(format: "%.2f", item.alpha))", ANSI.yellow)) }
    if item.viewObject?.specialTrace != nil, let trace = item.viewObject?.specialTrace, !trace.isEmpty {
        flags.append(ANSI.wrap("id=\"\(trace)\"", ANSI.green))
    }

    let connector = depth == 0 ? "" : (isLast ? "└─ " : "├─ ")
    let classColored = ANSI.wrap(className, ANSI.bold + ANSI.cyan)
    let frameColored = ANSI.wrap(frameStr, ANSI.gray)
    let flagStr = flags.isEmpty ? "" : " [\(flags.joined(separator: ", "))]"

    let line = "\(prefix)\(connector)\(classColored) \(frameColored)\(flagStr)"

    var lines: [String] = [line]

    if let subitems = item.subitems {
        let childPrefix = depth == 0 ? "" : (prefix + (isLast ? "   " : "│  "))
        for (i, sub) in subitems.enumerated() {
            let childIsLast = (i == subitems.count - 1)
            if let childOutput = formatDisplayItem(
                sub,
                depth: depth + 1,
                maxDepth: maxDepth,
                filter: filter,
                isLast: childIsLast,
                prefix: childPrefix
            ) {
                lines.append(childOutput)
            }
        }
    }

    let result = lines.joined(separator: "\n")

    // Filter: only return if any line matches
    if let filter, !filter.isEmpty {
        let plain = result.replacingOccurrences(of: "\u{1B}\\[[0-9;]*m", with: "", options: .regularExpression)
        if !plain.localizedCaseInsensitiveContains(filter) {
            return nil
        }
    }

    return result
}

// MARK: - Hierarchy Formatting (JSON)

private func displayItemToDict(_ item: LookinDisplayItem, depth: Int = 0, maxDepth: Int?) -> [String: Any] {
    if let maxDepth, depth > maxDepth { return [:] }

    let className = item.viewObject?.classChainList?.first
        ?? item.layerObject?.classChainList?.first
        ?? item.customDisplayTitle
        ?? "?"

    var dict: [String: Any] = [
        "class": className,
        "frame": [
            "x": item.frame.origin.x,
            "y": item.frame.origin.y,
            "width": item.frame.size.width,
            "height": item.frame.size.height,
        ],
    ]

    if item.isHidden { dict["hidden"] = true }
    if item.alpha < 1.0 { dict["alpha"] = item.alpha }
    if let trace = item.viewObject?.specialTrace, !trace.isEmpty {
        dict["accessibilityIdentifier"] = trace
    }

    if let subitems = item.subitems, !subitems.isEmpty {
        let maxD = maxDepth
        dict["subviews"] = subitems.compactMap { sub -> [String: Any]? in
            let d = displayItemToDict(sub, depth: depth + 1, maxDepth: maxD)
            return d.isEmpty ? nil : d
        }
    }

    return dict
}

// MARK: - Raw Dump

private func dumpRawHierarchy(_ hierarchy: LookinHierarchyInfo) {
    if let appInfo = hierarchy.appInfo {
        print("AppInfo:")
        print("  name: \(appInfo.appName ?? "nil")")
        print("  bundle: \(appInfo.appBundleIdentifier ?? "nil")")
        print("  device: \(appInfo.deviceDescription ?? "nil")")
        print("  osVersion: \(appInfo.osMainVersion)")
        print("  osDescription: \(appInfo.osDescription ?? "nil")")
        print("")
    }

    if let items = hierarchy.displayItems {
        print("DisplayItems: \(items.count) root(s)")
        func dumpItem(_ item: LookinDisplayItem, indent: Int) {
            let pad = String(repeating: "  ", count: indent)
            let cls = item.viewObject?.classChainList?.first ?? "?"
            let f = item.frame
            print("\(pad)\(cls) frame=(\(f.origin.x),\(f.origin.y),\(f.size.width),\(f.size.height)) hidden=\(item.isHidden) alpha=\(item.alpha)")

            if let chain = item.viewObject?.classChainList, chain.count > 1 {
                print("\(pad)  classChain: \(chain.joined(separator: " > "))")
            }
            if let subitems = item.subitems {
                for sub in subitems { dumpItem(sub, indent: indent + 1) }
            }
        }
        for item in items { dumpItem(item, indent: 1) }
    }
}

// MARK: - Main

private let helpText = """
lookin-cli — CLI view hierarchy inspector for iOS apps via LookinServer

USAGE:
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

REQUIREMENTS:
  The target iOS app must integrate LookinServer SDK.
  Install via SPM: https://github.com/QMUI/LookinServer

EXAMPLES:
  lookin-cli                         # Dump simulator app hierarchy
  lookin-cli --device                # Dump USB device app hierarchy
  lookin-cli --filter=Canvas         # Only show Canvas-related views
  lookin-cli --depth=3               # Limit to 3 levels deep
  lookin-cli --json                  # Machine-readable JSON output
  lookin-cli --json --filter=UILabel # JSON, filtered to UILabel branches
"""

func run() {
    let opts = CLIOptions.parse(CommandLine.arguments)

    if opts.showHelp {
        print(helpText)
        return
    }

    ANSI.enabled = !opts.noColor && !opts.jsonMode
    let ports = opts.useDevice ? LookinProtocol.devicePorts : LookinProtocol.simulatorPorts

    if opts.verbose {
        fputs("Connecting to \(opts.host) (\(opts.useDevice ? "device" : "simulator"))...\n", stderr)
    }

    guard let (input, output, port) = connectToLookinServer(host: opts.host, ports: ports, verbose: opts.verbose) else {
        fputs("ERROR: Could not connect to LookinServer.\n", stderr)
        fputs("Make sure the app is running and has LookinServer SDK integrated.\n", stderr)
        exit(1)
    }

    defer {
        input.close()
        output.close()
    }

    if !opts.jsonMode {
        fputs("Connected on port \(port)\n", stderr)
    }

    // Send hierarchy request
    let tag = UInt32(Date().timeIntervalSince1970) & 0xFFFFFF
    let request = PTFrame(
        version: LookinProtocol.frameVersion,
        type: LookinProtocol.requestTypeHierarchy,
        tag: tag,
        payloadSize: 0
    )
    sendFrame(request, payload: nil, via: output)

    // Read response header
    guard let headerData = readExactly(LookinProtocol.frameHeaderSize, from: input, timeout: LookinProtocol.timeout),
          let responseFrame = PTFrame.parse(from: headerData) else {
        fputs("ERROR: No response from server (timeout)\n", stderr)
        exit(1)
    }

    if opts.verbose {
        fputs("Response: type=\(responseFrame.type) tag=\(responseFrame.tag) payload=\(responseFrame.payloadSize) bytes\n", stderr)
    }

    // Read payload
    guard responseFrame.payloadSize > 0,
          let payloadData = readExactly(Int(responseFrame.payloadSize), from: input, timeout: LookinProtocol.timeout) else {
        fputs("ERROR: Empty or truncated payload\n", stderr)
        exit(1)
    }

    // Deserialize
    do {
        let unarchiver = try NSKeyedUnarchiver(forReadingFrom: payloadData)
        unarchiver.requiresSecureCoding = false
        let root = unarchiver.decodeObject(forKey: NSKeyedArchiveRootObjectKey)
        unarchiver.finishDecoding()

        let hierarchy: LookinHierarchyInfo? = {
            if let h = root as? LookinHierarchyInfo { return h }
            if let att = root as? LookinConnectionResponseAttachment {
                if let h = att.data as? LookinHierarchyInfo { return h }
                if let d = att.data as? Data,
                   let inner = try? NSKeyedUnarchiver(forReadingFrom: d) {
                    inner.requiresSecureCoding = false
                    let obj = inner.decodeObject(forKey: NSKeyedArchiveRootObjectKey) as? LookinHierarchyInfo
                    inner.finishDecoding()
                    return obj
                }
            }
            return nil
        }()

        guard let hierarchy else {
            fputs("ERROR: Could not decode LookinHierarchyInfo from payload\n", stderr)
            exit(1)
        }

        // Raw mode
        if opts.rawMode {
            dumpRawHierarchy(hierarchy)
            return
        }

        // JSON mode
        if opts.jsonMode {
            var output: [String: Any] = [:]
            if let appInfo = hierarchy.appInfo {
                output["app"] = [
                    "name": appInfo.appName ?? "",
                    "bundle": appInfo.appBundleIdentifier ?? "",
                    "device": appInfo.deviceDescription ?? "",
                ]
            }
            if let items = hierarchy.displayItems {
                output["windows"] = items.map { displayItemToDict($0, maxDepth: opts.maxDepth) }
            }
            if let jsonData = try? JSONSerialization.data(withJSONObject: output, options: [.prettyPrinted, .sortedKeys]),
               let jsonStr = String(data: jsonData, encoding: .utf8) {
                print(jsonStr)
            }
            return
        }

        // Tree mode (default)
        if let appInfo = hierarchy.appInfo {
            let appName = appInfo.appName ?? "App"
            let device = appInfo.deviceDescription ?? ""
            print(ANSI.wrap("=== \(appName) ===", ANSI.bold))
            if !device.isEmpty {
                print(ANSI.wrap(device, ANSI.gray))
            }
            print("")
        }

        if let items = hierarchy.displayItems {
            for item in items {
                if let tree = formatDisplayItem(
                    item,
                    maxDepth: opts.maxDepth,
                    filter: opts.filter
                ) {
                    print(tree)
                    print("")
                }
            }
        }

    } catch {
        fputs("ERROR: Deserialization failed: \(error)\n", stderr)
        exit(1)
    }
}

run()
