// Renders the app icon SVG to a 1024x1024 PNG with a transparent background,
// using WebKit so SVG filters (blur, grain) render as in a browser.
// Usage: swift app/scripts/render-icon.swift app/Resources/AppIcon.svg app/Resources/AppIcon.png

import AppKit
import WebKit

let args = CommandLine.arguments
guard args.count == 3 else {
    FileHandle.standardError.write(Data("usage: render-icon.swift <in.svg> <out.png>\n".utf8))
    exit(2)
}
let input = URL(fileURLWithPath: args[1])
let output = URL(fileURLWithPath: args[2])
let size = 1024

@MainActor
final class Renderer: NSObject, WKNavigationDelegate {
    let webView: WKWebView

    override init() {
        webView = WKWebView(frame: NSRect(x: 0, y: 0, width: size, height: size))
        super.init()
        webView.setValue(false, forKey: "drawsBackground")  // keep transparency
        webView.navigationDelegate = self
    }

    func load() throws {
        let svg = try String(contentsOf: input, encoding: .utf8)
        let html = """
            <!doctype html><html><head><style>
            html,body{margin:0;padding:0;background:transparent;overflow:hidden}
            svg{display:block;width:\(size)px;height:\(size)px}
            </style></head><body>\(svg)</body></html>
            """
        webView.loadHTMLString(html, baseURL: nil)
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        MainActor.assumeIsolated {
            // Give filters a moment to rasterize before the snapshot.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.snapshot() }
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        FileHandle.standardError.write(Data("load failed: \(error)\n".utf8))
        exit(1)
    }

    func snapshot() {
        let config = WKSnapshotConfiguration()
        config.rect = NSRect(x: 0, y: 0, width: size, height: size)
        config.snapshotWidth = NSNumber(value: size)
        webView.takeSnapshot(with: config) { image, error in
            guard let image else {
                FileHandle.standardError.write(Data("snapshot failed: \(String(describing: error))\n".utf8))
                exit(1)
            }
            // Redraw into an exact 1024x1024 RGBA bitmap regardless of screen scale.
            guard let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: 0, bitsPerPixel: 0)
            else { exit(1) }
            rep.size = NSSize(width: size, height: size)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            NSColor.clear.set()
            NSRect(x: 0, y: 0, width: size, height: size).fill()
            image.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
            NSGraphicsContext.restoreGraphicsState()
            guard let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
            do {
                try png.write(to: output)
                print("wrote \(output.path) (\(size)x\(size))")
                exit(0)
            } catch {
                FileHandle.standardError.write(Data("write failed: \(error)\n".utf8))
                exit(1)
            }
        }
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    let renderer = Renderer()
    do { try renderer.load() } catch {
        FileHandle.standardError.write(Data("read failed: \(error)\n".utf8))
        exit(1)
    }
    // Keep the renderer alive while WebKit works; exit() ends the process.
    withExtendedLifetime(renderer) { app.run() }
}
