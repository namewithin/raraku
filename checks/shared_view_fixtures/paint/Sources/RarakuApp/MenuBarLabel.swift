import SwiftUI
struct MenuBarGlyph: View { var body: some View { Image(nsImage: menuBarGlyph).renderingMode(.template) } }
struct MenuBarLabel: View { var title: String
  var body: some View { HStack { MenuBarGlyph(); Text(title) } } }
