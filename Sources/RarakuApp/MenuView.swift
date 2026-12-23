import AppKit
import RarakuCore
import Charts
import SwiftUI

/// SwiftUI and AppKit export other types with this name.
typealias Category = RarakuCore.Category

extension Category {
    /// Bar and legend colour, from the one category table.
    var color: Color {
        let c = colorHex
        return Color(red: Double(c >> 16 & 0xFF) / 255, green: Double(c >> 8 & 0xFF) / 255, blue: Double(c & 0xFF) / 255)
    }
}

/// The whole menu: wasted dollars for one provider and window, by cause, per day, and the worst sessions.
struct MenuView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            tabs
            if let menu = model.menu, let m = menu.windows[model.window]?[model.provider] {
                summary(m)
                card("By cause") { categories(m) }
                card("Daily, last 30 days") { chart(menu.chart[model.provider] ?? [], days: menu.days) }
                let rows = menu.topSessions[model.window]?[model.provider] ?? []
                card("Top sessions") { sessions(rows) }
                if rows.isEmpty == false {
                    card("What to do") { hints(rows) }
                }
                if m.unpricedTokens > 0 {
                    Text("Unpriced tokens: \(m.unpricedTokens) (model has no price, not in the dollars above)")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                let unpriced = menu.unpricedModels.filter { $0.hasPrefix(model.provider.rawValue + ":") }
                    .map { String($0.dropFirst(model.provider.rawValue.count + 1)) }
                if !unpriced.isEmpty {
                    Text("Unpriced: \(unpriced.joined(separator: ", "))")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text("Scanning logs...").font(.system(size: 13)).foregroundStyle(.secondary)
            }
            footer
        }
        .padding(14)
        .frame(width: 650, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: parts

    private func card<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(.secondary)
            content()
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04)))
    }

    private var tabs: some View {
        HStack(spacing: 0) {
            segmented([(Provider.claude, "Claude"), (Provider.codex, "Codex")], selected: model.provider) { model.provider = $0 }
            Spacer()
            segmented([("today", "Today"), ("7d", "7d"), ("30d", "30d"), ("all", "All")], selected: model.window) { model.window = $0 }
        }
    }

    private func segmented<ID: Hashable>(_ items: [(ID, String)], selected: ID, pick: @escaping (ID) -> Void) -> some View {
        HStack(spacing: 2) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                let on = selected == item.0
                Button { pick(item.0) } label: {
                    Text(item.1)
                        .font(.system(size: 12, weight: on ? .semibold : .regular))
                        .foregroundStyle(on ? Color.primary : Color.secondary)
                        .padding(.horizontal, 12).padding(.vertical, 4)
                        .contentShape(RoundedRectangle(cornerRadius: 6))
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(on ? Color(nsColor: .controlBackgroundColor) : Color.clear)
                                .shadow(color: .black.opacity(on ? 0.15 : 0), radius: 1.5, y: 0.5)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.06)))
    }

    private func summary(_ m: ProviderMenu) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(MenuModel.usd(m.usdWaste))
                .font(.system(size: 30, weight: .semibold, design: .rounded))
                .monospacedDigit()
            Text("wasted - \(String(format: "%.1f", m.pctCost))% of \(MenuModel.usd(m.usdTotal))")
                .font(.system(size: 13))
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
    }

    private func categories(_ m: ProviderMenu) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(m.wasteRows, id: \.key) { r in
                HStack(spacing: 0) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(r.category.color)
                        .frame(width: 10, height: 10)
                        .padding(.trailing, 8)
                    Text(r.label).frame(width: 150, alignment: .leading)
                    Text(MenuModel.usd(r.usd)).frame(width: 110, alignment: .trailing)
                    Text(String(format: "%.1f%%", r.pctCost)).frame(width: 80, alignment: .trailing)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .font(.system(size: 13))
                .monospacedDigit()
            }
        }
    }

    private func chart(_ points: [ChartPoint], days: [String]) -> some View {
        let peak = days.map { d in points.filter { $0.date == d }.reduce(0) { $0 + $1.usd } }.max() ?? 0
        return Chart {
            ForEach(Array(points.enumerated()), id: \.offset) { _, pt in
                BarMark(x: .value("Day", pt.date), y: .value("USD", pt.usd), width: .ratio(0.65))
                    .foregroundStyle(by: .value("Cause", pt.category.rawValue))
            }
        }
        .chartForegroundStyleScale(domain: Category.waste.map { $0.rawValue }, range: Category.waste.map { $0.color })
        .chartLegend(.hidden)
        .chartYScale(domain: 0...(peak > 0 ? peak : 1))
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: [days.first ?? "", days.last ?? ""]) { v in
                AxisValueLabel {
                    Text(String((v.as(String.self) ?? "").dropFirst(5)))
                        .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize()
                }
            }
        }
        .frame(height: 105)
        .padding(.horizontal, 12)
    }

    private func sessions(_ rows: [SessionRow]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, s in
                HStack(spacing: 12) {
                    Text(s.name).font(.system(size: 13)).lineLimit(1).truncationMode(.tail).frame(width: 180, alignment: .leading)
                    Text(s.date).foregroundStyle(.secondary).frame(width: 72, alignment: .leading)
                    Text("\(MenuModel.usd(s.usdWaste)) of \(MenuModel.usd(s.usdTotal)) (\(String(format: "%.1f", s.pct))%)")
                        .lineLimit(1).minimumScaleFactor(0.85).frame(width: 208, alignment: .leading)
                    Text(s.causeLabel)
                        .font(.system(size: 11)).fixedSize()
                        .padding(.horizontal, 9).padding(.vertical, 2)
                        .background(Capsule().fill(Color.primary.opacity(0.08)))
                    Spacer(minLength: 0)
                }
                .font(.system(size: 12))
                .monospacedDigit()
            }
        }
    }

    private func hints(_ rows: [SessionRow]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Category.waste.filter { k in rows.contains { $0.cause == k } }, id: \.self) { k in
                (Text("\(k.causeLabel):").fontWeight(.semibold)
                    + Text(" \(k.hint)").foregroundColor(.secondary))
                    .font(.system(size: 12))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var footerNote: String {
        let asOf = model.menu?.pricesAsOf ?? ""
        return asOf.isEmpty ? MenuModel.priceNote : "\(MenuModel.priceNote) - prices as of \(asOf)"
    }

    private var footer: some View {
        VStack(spacing: 8) {
            Divider()
            HStack {
                Text(footerNote).font(.system(size: 12)).foregroundStyle(.secondary)
                Spacer()
                Button("Refresh") { model.refresh() }.buttonStyle(.plain).font(.system(size: 11))
                Button("Quit") { NSApplication.shared.terminate(nil) }.buttonStyle(.plain).font(.system(size: 11))
            }
        }
    }
}
