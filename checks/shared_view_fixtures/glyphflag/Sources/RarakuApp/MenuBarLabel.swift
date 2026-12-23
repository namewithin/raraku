import SwiftUI
struct MenuBarGlyph: View { var menu = false; var body: some View { if menu { OldMenu() } else { Image(nsImage: menuBarGlyph).renderingMode(.template) } } }
struct MenuBarLabel: View { var title: String
  var body: some View { HStack { MenuBarGlyph(); Text(title) } } }
