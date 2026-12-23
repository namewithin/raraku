import SwiftUI
struct MenuBarGlyph: View { var body: some View { Image(nsImage: menuBarGlyph).renderingMode(.template) } }
struct MenuBarLabel: View { var title: String; var renderOnly = false
  var body: some View { if renderOnly { OldMenu() } else { HStack { MenuBarGlyph(); Text(title) } } } }
