import XCTest
import CryptoKit

#if !os(macOS)
/// Box collector for the /screens iOS driver (screens/references/platform-apple.md
/// "Box sidecars"). Mirrors the web collector `boxes.ts`: it produces the
/// `<png>.boxes.json` sidecar in screenshot PNG pixels.
///
/// The driver takes the screenshot FIRST, then calls `BoxCollector.sidecar(app:png:)`
/// once with the exact PNG bytes it writes. One `app.snapshot()` call yields the whole
/// accessibility tree (no per-element `descendants` queries). The collector times itself:
/// after the first collection slower than `maxSeconds` it switches itself off for the rest
/// of the run. Any failure returns nil (no sidecar); a capture never fails because of it.
///
/// Instantiated verbatim next to `ScreensCatalogTests.swift` in the UI test target; never
/// edited per project.
@MainActor
enum BoxCollector {
    nonisolated static let maxComponents = 60
    nonisolated static let maxTextLines = 300
    nonisolated static let minComponentPx = 48
    nonisolated static let maxSeconds = 2.0
    nonisolated private static let maxNodes = 5000

    /// Set after the first collection slower than `maxSeconds`.
    private(set) static var disabled = false

    struct Box: Codable, Equatable {
        var x: Int, y: Int, w: Int, h: Int
    }
    struct Component: Codable {
        var id: String, kind: String, label: String, box: Box
    }
    struct Chrome: Codable {
        var kind: String, box: Box
    }
    struct TextLine: Codable {
        var text: String, box: Box
    }
    struct Size: Codable, Equatable {
        var w: Int, h: Int
    }
    struct Boxes: Codable {
        var v = 1
        var pngSha256: String
        var size: Size
        var scale: Double
        var components: [Component]
        var chrome: [Chrome]
        var text: [TextLine]
    }

    /// Sidecar JSON bytes for `png` (the exact bytes written to disk), or nil when the
    /// collector is off or failed. Callable from the nonisolated catalog test; XCUITest runs
    /// on the main thread, anything else yields nil.
    nonisolated static func sidecar(app: XCUIApplication, png: Data) -> Data? {
        guard Thread.isMainThread else { return nil }
        return MainActor.assumeIsolated {
            collect(app: app, png: png).flatMap { try? JSONEncoder().encode($0) }
        }
    }

    /// Writes `<png url>.boxes.json` next to the PNG; silently does nothing on any failure.
    nonisolated static func write(app: XCUIApplication, png: Data, beside pngURL: URL) {
        guard let json = sidecar(app: app, png: png) else { return }
        try? json.write(to: URL(fileURLWithPath: pngURL.path + ".boxes.json"))
    }

    static func collect(app: XCUIApplication, png: Data) -> Boxes? {
        guard !disabled else { return nil }
        let started = Date()
        defer {
            if Date().timeIntervalSince(started) > maxSeconds {
                disabled = true
                print("BoxCollector: collection took longer than \(maxSeconds)s, off for the rest of the run")
            }
        }
        guard let size = pngSize(png), let root = try? app.snapshot() else { return nil }
        let window = root.frame
        guard window.width > 0, window.height > 0 else { return nil }
        let scale = Double(size.w) / Double(window.width)

        var walker = Walker(window: window, scale: scale, size: size)
        walker.visit(root, path: "", depth: 0)
        return walker.finish(png: png, size: size, scale: scale)
    }

    /// Width and height from the PNG IHDR chunk.
    static func pngSize(_ png: Data) -> Size? {
        guard png.count >= 24, png.starts(with: [0x89, 0x50, 0x4E, 0x47]) else { return nil }
        func be(_ at: Int) -> Int {
            png[png.startIndex + at ..< png.startIndex + at + 4].reduce(0) { $0 << 8 | Int($1) }
        }
        return Size(w: be(16), h: be(20))
    }

    @MainActor
    private struct Walker {
        let window: CGRect
        let scale: Double
        let size: Size
        var nodes = 0
        var components: [Component] = []
        var chrome: [Chrome] = []
        var lines: [TextLine] = []
        var navBarTop: Double?

        init(window: CGRect, scale: Double, size: Size) {
            self.window = window
            self.scale = scale
            self.size = size
        }

        func box(_ frame: CGRect) -> Box? {
            let clipped = frame.intersection(window)
            guard !clipped.isNull, clipped.width > 0, clipped.height > 0 else { return nil }
            let x = max(0, Int(((clipped.minX - window.minX) * scale).rounded(.down)))
            let y = max(0, Int(((clipped.minY - window.minY) * scale).rounded(.down)))
            let x2 = min(size.w, Int(((clipped.maxX - window.minX) * scale).rounded(.up)))
            let y2 = min(size.h, Int(((clipped.maxY - window.minY) * scale).rounded(.up)))
            return x2 > x && y2 > y ? Box(x: x, y: y, w: x2 - x, h: y2 - y) : nil
        }

        static func clean(_ text: String, _ max: Int) -> String {
            let flat = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            return String(flat.prefix(max))
        }

        static func kind(of type: XCUIElement.ElementType) -> String? {
            switch type {
            case .cell: return "list-row"
            case .button: return "button"
            case .image: return "image"
            case .table, .collectionView: return "list-row"
            case .alert, .sheet, .popover, .dialog: return "dialog"
            case .toolbar: return "toolbar"
            case .textField, .secureTextField, .searchField, .textView: return "form"
            case .other, .scrollView, .group: return "card"
            default: return nil
            }
        }

        /// First visible static text below `element`, the best label for an unlabeled container.
        static func firstText(_ element: XCUIElementSnapshot, depth: Int = 0) -> String {
            if element.elementType == .staticText, !element.label.isEmpty { return element.label }
            guard depth < 6 else { return "" }
            for child in element.children {
                let found = firstText(child, depth: depth + 1)
                if !found.isEmpty { return found }
            }
            return ""
        }

        mutating func visit(_ element: XCUIElementSnapshot, path: String, depth: Int) {
            guard nodes < BoxCollector.maxNodes, depth < 40 else { return }
            nodes += 1
            let type = element.elementType
            let frame = element.frame

            switch type {
            case .navigationBar:
                if let b = box(frame) {
                    chrome.append(Chrome(kind: "sticky-header", box: b))
                    navBarTop = Double(frame.minY - window.minY)
                }
                collectText(element)   // titles are screen text, buttons inside are chrome
                return
            case .tabBar:
                if let b = box(frame) { chrome.append(Chrome(kind: "tab-bar", box: b)) }
                return
            case .statusBar, .keyboard:
                return
            case .staticText:
                if lines.count < BoxCollector.maxTextLines, !element.label.isEmpty,
                   let b = box(frame), b.h >= 4 {
                    lines.append(TextLine(text: Walker.clean(element.label, 200), box: b))
                }
                return
            default:
                break
            }

            let identifier = element.identifier
            if let kind = Walker.kind(of: type), depth > 0,
               !(identifier.isEmpty && [.other, .scrollView, .group, .table, .collectionView].contains(type)),
               let b = box(frame), b.w >= BoxCollector.minComponentPx, b.h >= BoxCollector.minComponentPx {
                let own = element.label.isEmpty ? element.title : element.label
                let label = Walker.clean(own.isEmpty ? Walker.firstText(element) : own, 60)
                let id = identifier.isEmpty ? "\(path)>\(type.rawValue)" : identifier
                components.append(Component(id: id, kind: kind, label: label, box: b))
            }

            var counts: [UInt: Int] = [:]
            for child in element.children {
                let n = (counts[child.elementType.rawValue] ?? 0) + 1
                counts[child.elementType.rawValue] = n
                visit(child, path: "\(path)>t\(child.elementType.rawValue)[\(n)]", depth: depth + 1)
            }
        }

        /// Static texts inside chrome (nav bar titles) still count as screen text.
        mutating func collectText(_ element: XCUIElementSnapshot) {
            for child in element.children {
                if child.elementType == .staticText {
                    visit(child, path: "", depth: 1)
                } else {
                    collectText(child)
                }
            }
        }

        mutating func finish(png: Data, size: Size, scale: Double) -> Boxes {
            // Status bar: not part of the app's tree. Its height is the window's top safe-area
            // inset; a nav bar starts right below it, otherwise fall back to the device class.
            let inset: Double
            if let top = navBarTop, top >= 20, top <= 80 {
                inset = top
            } else if window.width <= 375 {
                inset = window.height <= 667 ? 20 : 44
            } else {
                inset = window.height >= 852 ? 59 : 47
            }
            if let b = box(CGRect(x: window.minX, y: window.minY, width: window.width, height: inset)) {
                chrome.insert(Chrome(kind: "status-bar", box: b), at: 0)
            }

            // Same box twice: keep the one with an accessibility identifier (no path ">"), else the first.
            var byBox: [String: Component] = [:]
            var order: [String] = []
            for c in components {
                let key = "\(c.box.x),\(c.box.y),\(c.box.w),\(c.box.h)"
                if let prev = byBox[key] {
                    if prev.id.contains(">t") && !c.id.contains(">t") { byBox[key] = c }
                } else {
                    byBox[key] = c
                    order.append(key)
                }
            }
            let kept = order.compactMap { byBox[$0] }
                .sorted { $0.box.w * $0.box.h > $1.box.w * $1.box.h }
                .prefix(BoxCollector.maxComponents)
            var seen: [String: Int] = [:]
            let numbered: [Component] = kept.map { c in
                let n = (seen[c.id] ?? 0) + 1
                seen[c.id] = n
                var out = c
                if n > 1 { out.id = "\(c.id)~\(n)" }
                return out
            }

            lines.sort { abs($0.box.y - $1.box.y) > 2 * Int(scale) ? $0.box.y < $1.box.y : $0.box.x < $1.box.x }
            return Boxes(
                pngSha256: SHA256.hash(data: png).map { String(format: "%02x", $0) }.joined(),
                size: size,
                scale: scale,
                components: numbered,
                chrome: chrome,
                text: lines
            )
        }
    }
}
#endif
