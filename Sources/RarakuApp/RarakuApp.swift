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

    /// Writes the PNGs a check reads: the menu for each provider and window (the same MenuView the menu shows),
    /// the menu-bar glyph, and the menu-bar label tinted for a light and a dark bar.
    private static func render(into dir: String) {
        let model = AppModel()
        model.loadNow()
        for provider in Provider.allCases {
            for window in ["today", "30d"] {
                model.provider = provider
                model.window = window
                save(ImageRenderer(content: MenuView(model: model)).at(scale: 2).cgImage, "\(provider.rawValue)-\(window).png", in: dir)
            }
        }
        // the menu bar tints a template at full strength: black on a light bar, white on a dark one
        save(ImageRenderer(content: MenuBarGlyph().foregroundStyle(Color.black)).at(scale: 2).cgImage, "menubar-glyph.png", in: dir)
        save(ImageRenderer(content: MenuBarLabel(title: model.title).foregroundStyle(Color.black)).at(scale: 2).cgImage, "menubar-label-light.png", in: dir)
        save(ImageRenderer(content: MenuBarLabel(title: model.title).foregroundStyle(Color.white)).at(scale: 2).cgImage, "menubar-label-dark.png", in: dir)
    }

    private static func save(_ image: CGImage?, _ name: String, in dir: String) {
        guard let image, let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name))
    }
}
