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
            Text(model.title)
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
    }
}
