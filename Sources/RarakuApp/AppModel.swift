import RarakuCore
import SwiftUI

/// What the menu shows: the numbers, and which provider and window are picked.
@MainActor
final class AppModel: ObservableObject {
    @Published var provider = Provider.claude
    @Published var window = "today"
    @Published var menu: MenuModel?
    @Published var scanning = false
    private var timer: Timer?

    /// Logs under the home folder (or the RARAKU_* variables); prices compiled in, a file in Application Support merged over them.
    private static func config() -> AnalyzerConfig { .standard() }

    var title: String { menu?.title ?? "$…" }

    /// Reads everything now and returns when the numbers are ready.
    func loadNow() {
        let result = Analyzer.run(Self.config())
        menu = MenuModel(result)
    }

    /// Reads now, then every five minutes, in the background.
    func startRefreshing() {
        timer?.invalidate()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        guard !scanning else { return }
        scanning = true
        let cfg = Self.config()
        Task.detached {
            let result = Analyzer.run(cfg)
            let menu = MenuModel(result)
            try? writeSnapshot(result.json, to: AnalyzerConfig.supportDir + "/snapshot.json")
            await MainActor.run {
                self.menu = menu
                self.scanning = false
            }
        }
    }
}

extension ImageRenderer {
    /// The renderer at a pixel scale (2 = retina).
    @MainActor func at(scale s: CGFloat) -> Self {
        scale = s
        return self
    }
}
