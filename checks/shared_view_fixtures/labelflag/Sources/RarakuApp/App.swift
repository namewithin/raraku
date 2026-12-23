import SwiftUI
@main struct App: SwiftUI.App { @StateObject var model = Model()
  var body: some Scene { MenuBarExtra { MenuView(model: model) } label: { MenuBarLabel(title: model.title) } } }
func renderAll(_ m: Model) { if ProcessInfo.processInfo.environment["RARAKU_RENDER_DIR"] != nil { m.provider = .codex; m.window = .d30; _ = ImageRenderer(content: MenuView(model: m)); save(ImageRenderer(content: MenuBarLabel(title: m.title, renderOnly: true)).cgImage, "claude-today.png"); save(ImageRenderer(content: MenuBarGlyph().foregroundStyle(Color.black)).cgImage, "g.png"); save(ImageRenderer(content: MenuBarLabel(title: m.title).foregroundStyle(Color.white)).cgImage, "l.png") } }
