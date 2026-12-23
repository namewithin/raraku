#!/bin/zsh
# shared_view.py must pass a correct fixture and fail each wrong one.
set -u; T=$(mktemp -d); here=${0:A:h}
mk() { rm -rf $T/$1; mkdir -p $T/$1/Sources/RarakuApp; }
app='import SwiftUI
@main struct App: SwiftUI.App { @StateObject var model = Model()
  var body: some Scene { MenuBarExtra { MenuView(model: model) } label: { MenuBarLabel(title: model.title).task { model.go() } } } }
func renderAll(_ m: Model) { if ProcessInfo.processInfo.environment["RARAKU_RENDER_DIR"] != nil { m.provider = .codex; m.window = .d30; save(ImageRenderer(content: MenuView(model: m)).at(scale: 2).cgImage, "a.png"); save(ImageRenderer(content: MenuBarGlyph().foregroundStyle(Color.black)).cgImage, "g.png"); save(ImageRenderer(content: MenuBarLabel(title: m.title).foregroundStyle(Color.white)).cgImage, "l.png") } }'
view='import SwiftUI
struct MenuView: View { @ObservedObject var model: Model
  @State private var hover = false
  var title: String { "t" }
  var body: some View { Text(title) } }'
lbl='import SwiftUI
struct MenuBarGlyph: View { var body: some View { Image(nsImage: menuBarGlyph).renderingMode(.template) } }
struct MenuBarLabel: View { var title: String
  var body: some View { HStack { MenuBarGlyph(); Text(title) } } }'
put() { mk $1; print -r -- "$2" > $T/$1/Sources/RarakuApp/App.swift; print -r -- "$3" > $T/$1/Sources/RarakuApp/MenuView.swift; print -r -- "${4:-$lbl}" > $T/$1/Sources/RarakuApp/MenuBarLabel.swift; }
put good "$app" "$view"
put flag "${app//"MenuView(model: m)"/MenuView(model: m, renderOnly: true)}" "${view//"@State private var hover = false"/var renderOnly = false}"
put flagvar "$app" "${view//"@State private var hover = false"/var renderOnly: Bool = false}"
put modifier "${app//"MenuView(model: m))"/MenuView(model: m).frame(width: 900))}" "$view"
put other "${app//"ImageRenderer(content: MenuView(model: m))"/ImageRenderer(content: Text(\"old\"))}" "$view"
put nolabel "${app//"label: { MenuBarLabel(title: model.title).task { model.go() } }"/label: { Text(\"x\") }}" "$view"
put onlylabel "${app//"ImageRenderer(content: MenuView(model: m))"/ImageRenderer(content: MenuBarLabel(title: \"x\"))}" "$view"
put overlay "${app//"ImageRenderer(content: MenuView(model: m))"/ImageRenderer(content: Image(nsImage: menuBarGlyph).overlay(OldMenu()))}" "$view"
put labelmod "${app//"MenuBarGlyph().foregroundStyle(Color.black)"/MenuBarGlyph().overlay(OldMenu())}" "$view"
initline='init(model: Model) { self.model = model }'
put ownInit "$app" "${view//"var title"/$initline
  var title}"
put envbranch "$app" "${view//"Text(title)"/if ProcessInfo.processInfo.environment[\"RARAKU_RENDER_DIR\"] != nil { Text(title) } else { EmptyView() }}"
mk child; print -r -- "$lbl" > $T/child/Sources/RarakuApp/MenuBarLabel.swift; print -r -- "$app" > $T/child/Sources/RarakuApp/App.swift; print -r -- "${view//"Text(title)"/Rows()}" > $T/child/Sources/RarakuApp/MenuView.swift
print -r -- 'import SwiftUI
struct Rows: View { var body: some View { if CommandLine.arguments.count > 1 { Text("a") } } }' > $T/child/Sources/RarakuApp/Rows.swift
put modelflag "${app//"m.provider = .codex"/m.renderMode = true; m.provider = .codex}" "$view"
mk core; print -r -- "$lbl" > $T/core/Sources/RarakuApp/MenuBarLabel.swift; print -r -- "$app" > $T/core/Sources/RarakuApp/App.swift; print -r -- "$view" > $T/core/Sources/RarakuApp/MenuView.swift; mkdir -p $T/core/Sources/RarakuCore
print -r -- 'import Foundation
public let rendering = ProcessInfo.processInfo.environment["RARAKU_RENDER_DIR"] != nil' > $T/core/Sources/RarakuCore/Flags.swift
mk mainview; print -r -- "$lbl" > $T/mainview/Sources/RarakuApp/MenuBarLabel.swift; print -r -- "$app
struct OldMenu: View { var body: some View { Text(\"old\") } }" > $T/mainview/Sources/RarakuApp/App.swift; print -r -- "$view" > $T/mainview/Sources/RarakuApp/MenuView.swift
mk commented; print -r -- "$lbl" > $T/commented/Sources/RarakuApp/MenuBarLabel.swift; print -r -- "$app" > $T/commented/Sources/RarakuApp/App.swift; print -r -- "${view//"Text(title)"/Rows()}" > $T/commented/Sources/RarakuApp/MenuView.swift
print -r -- 'import SwiftUI
// rows of the menu
struct Rows: View { var body: some View { if CommandLine.arguments.count > 1 { Text("a") } } }' > $T/commented/Sources/RarakuApp/Rows.swift
put twice "$app" "$view
struct MenuView2 {}
extension X { struct MenuView {} }"
put unsaved "${app//"save(ImageRenderer(content: MenuView(model: m)).at(scale: 2).cgImage, \"a.png\")"/_ = ImageRenderer(content: MenuView(model: m))}" "$view"
put iffalse "${app//"label: { MenuBarLabel(title: model.title).task { model.go() } }"/label: { if false { MenuBarLabel(title: model.title) } else { Text(\"x\") } }}" "$view"
envdecl='@Environment(\.isRender) var isRender
  var body: some View { Image'
statedecl='var title: String; @State var hidden = false'
initdecl='var title: String; init(title: String) { self.title = title }'
p1='var body: some View { Image'; p2='var title: String'
put glyphenv "$app" "$view" "${lbl//$p1/$envdecl}"
put labelstate "$app" "$view" "${lbl//$p2/$statedecl}"
put labelinit "$app" "$view" "${lbl//$p2/$initdecl}"
put initopt "$app" "$view" "${lbl//$p2/var title: String; init?(title: String) { self.title = title }}"
put initgen "$app" "$view" "${lbl//$p2/var title: String; init<S: StringProtocol>(title: S) { self.title = String(title) }}"
put glyphinit "$app" "$view" "${lbl//'struct MenuBarGlyph: View {'/struct MenuBarGlyph: View { init?() {}}"
put comma "$app" "$view" "${lbl//$p2/var title: String, renderOnly = false}"
put fgshadow "$app" "$view" "$lbl
extension View { func foregroundStyle(_ c: Color) -> some View { self } }"
put paint "${app//"MenuBarGlyph().foregroundStyle(Color.black)"/MenuBarGlyph().foregroundStyle(ImagePaint(image: Image(nsImage: old)))}" "$view"
put overlay2 "${app//"MenuBarLabel(title: m.title).foregroundStyle(Color.white)"/MenuBarLabel(title: m.title).foregroundStyle(Color.white).overlay(OldMenu())}" "$view"
put envmod "${app//"MenuBarLabel(title: m.title).foregroundStyle(Color.white)"/MenuBarLabel(title: m.title).foregroundStyle(Color.white).environment(\\.isRender, true)}" "$view"
put extraarg "${app//"MenuBarLabel(title: m.title)"/MenuBarLabel(title: m.title, renderOnly: true)}" "$view"
fail=0
for k in flag flagvar modifier other ownInit envbranch modelflag nolabel onlylabel overlay labelmod unsaved iffalse glyphenv labelstate labelinit paint overlay2 envmod extraarg initopt initgen glyphinit comma fgshadow; do cmp -s $T/good/Sources/RarakuApp/App.swift $T/$k/Sources/RarakuApp/App.swift && cmp -s $T/good/Sources/RarakuApp/MenuView.swift $T/$k/Sources/RarakuApp/MenuView.swift && cmp -s $T/good/Sources/RarakuApp/MenuBarLabel.swift $T/$k/Sources/RarakuApp/MenuBarLabel.swift && { echo "selftest: $k fixture equals good"; fail=1; }; done
python3 $here/shared_view.py $T/good >/dev/null || { echo "selftest: good fixture rejected"; python3 $here/shared_view.py $T/good; fail=1; }
for k in flag flagvar modifier other ownInit twice envbranch child commented modelflag core mainview nolabel onlylabel overlay labelmod unsaved iffalse glyphenv labelstate labelinit paint overlay2 envmod extraarg initopt initgen glyphinit comma fgshadow; do
  python3 $here/shared_view.py $T/$k >/dev/null && { echo "selftest: $k fixture passed"; fail=1; }
done
for d in $here/shared_view_fixtures/*(/); do  # bypass attempts found in review; each must fail
  python3 $here/shared_view.py $d >/dev/null && { echo "selftest: ${d:t} fixture passed"; fail=1; }
done
[[ $fail == 0 ]] && echo "shared_view selftest OK"; exit $fail
