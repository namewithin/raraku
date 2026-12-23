import AppKit
import RarakuCore
import SwiftUI

@main
struct RarakuApp: App {
    @StateObject private var model = AppModel()

    init() {
        if let dir = ProcessInfo.processInfo.environment["RARAKU_RENDER_DIR"] {
            Self.render(into: dir)
            exit(0)
        }
    }

    var body: some Scene {
        MenuBarExtra {
            MenuView(model: model)
        } label: {
            MenuBarLabel(title: model.title)
                .task { model.startRefreshing() }
        }
        .menuBarExtraStyle(.window)
    }

    /// One PNG per provider and window, drawn from the same MenuView the menu shows.
    private static func render(into dir: String) {
        let model = AppModel()
        model.loadNow()
        for provider in Provider.allCases {
            for window in ["today", "30d"] {
                model.provider = provider
                model.window = window
                let renderer = ImageRenderer(content: MenuView(model: model)).at(scale: 2)
                guard let image = renderer.cgImage,
                      let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { continue }
                try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(provider.rawValue)-\(window).png"))
            }
        }
        // the menu-bar glyph (black on transparent) and the label in both colour schemes
        save(ImageRenderer(content: Image(nsImage: menuBarGlyph).renderingMode(.template).foregroundStyle(.black)).at(scale: 2).cgImage, "menubar-glyph.png", in: dir)
        // the menu bar tints a template at full strength: black on a light bar, white on a dark one
        for scheme in [ColorScheme.light, .dark] {
            let tint = scheme == .dark ? Color.white : Color.black
            save(ImageRenderer(content: MenuBarLabel(title: model.title).foregroundStyle(tint).environment(\.colorScheme, scheme)).at(scale: 2).cgImage,
                 "menubar-label-\(scheme == .dark ? "dark" : "light").png", in: dir)
        }
    }

    private static func save(_ image: CGImage?, _ name: String, in dir: String) {
        guard let image, let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name))
    }
}
