import SwiftUI
struct MenuView: View { @ObservedObject var model: Model
  @State private var hover = false
  var title: String { "t" }
  var body: some View { Text(title) } }
struct OldMenu: View { var body: some View { Text("old") } }
