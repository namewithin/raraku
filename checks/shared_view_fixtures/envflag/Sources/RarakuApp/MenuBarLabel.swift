import SwiftUI
private struct RenderKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues { var isRender: Bool { get { self[RenderKey.self] } set { self[RenderKey.self] = newValue } } }
struct MenuBarGlyph: View { var body: some View { Image(nsImage: menuBarGlyph).renderingMode(.template) } }
struct MenuBarLabel: View { var title: String; @Environment(\.isRender) var isRender
  var body: some View { if isRender { OldMenu() } else { HStack { MenuBarGlyph(); Text(title) } } } }
