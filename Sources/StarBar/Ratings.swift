import SwiftUI
import Charts

enum Storefront {
    static func flag(_ code: String) -> String {
        let region = code.uppercased()
        guard region.wholeMatch(of: /[A-Z]{2}/) != nil else { return "🌐" }
        let symbols = region.unicodeScalars.compactMap { UnicodeScalar(0x1F1E6 + $0.value - 65) }
        return String(String.UnicodeScalarView(symbols))
    }
}

struct Ratings: View {
    let product: Product
    let monitor: Monitor
    @State private var expanded: Shop?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                ForEach(product.shops, id: \.self) { shop in
                    RatingCard(shop: shop, product: product, monitor: monitor, expanded: expanded == shop) {
                        withAnimation(reduceMotion ? nil : PanelStyle.motion) {
                            expanded = expanded == shop ? nil : shop
                        }
                    }
                }
            }
            ForEach(product.shops, id: \.self) { shop in
                let feed = monitor.feeds[product.key(shop)] ?? Feed()
                if let error = feed.comments.errorMessage { warning(shop, String(appLocalized: "Reviews · \(error)")) }
                if let error = feed.scores.errorMessage, !monitor.config.bucketName.isEmpty || shop == .apple {
                    warning(shop, String(appLocalized: "Ratings · \(error)"))
                }
                if feed.comments.gap { warning(shop, String(appLocalized: "A sync gap exceeded seven days. Import missing reviews in Settings.")) }
                if expanded == shop {
                    RatingDetail(feed: feed, shop: shop, region: product.region)
                }
            }
        }
    }

    private func warning(_ shop: Shop, _ text: String) -> some View {
        Label(shop.rawValue + " " + text, systemImage: "exclamationmark.triangle.fill")
            .font(.caption).padding(.horizontal, 8)
    }
}

private struct RatingCard: View {
    @Environment(\.locale) private var locale
    let shop: Shop
    let product: Product
    let monitor: Monitor
    let expanded: Bool
    let toggle: () -> Void
    private var feed: Feed { monitor.feeds[product.key(shop)] ?? Feed() }
    private var accent: Color { shop == .apple ? PanelStyle.gold : PanelStyle.jade }
    private var latest: Rating? {
        shop == .apple && feed.emptyRegions?.contains(product.region) == true ? nil : feed.ratings.last
    }

    var body: some View {
        Button(action: toggle) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    Image(systemName: shop.icon)
                    Text(shop.rawValue).fontWeight(.semibold)
                    Spacer()
                    if shop == .play { Text("Lifetime").font(.caption).foregroundStyle(.secondary) }
                }
                .font(.system(size: 12)).frame(height: 18)
                if let latest {
                    HStack(spacing: 6) {
                        Text(latest.score, format: .number.precision(.fractionLength(2)))
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .monospacedDigit().fixedSize().contentTransition(.numericText())
                        Image(systemName: "star.fill").foregroundStyle(PanelStyle.gold.gradient)
                            .font(.system(size: 14))
                        Spacer(minLength: 0)
                        if feed.trend.count > 1 {
                            Sparkline(samples: feed.trend, color: accent)
                                .frame(maxWidth: 55, maxHeight: 29)
                        }
                    }.frame(height: 34)
                    HStack(spacing: 7) {
                        if let count = latest.count {
                            Text("\(count) ratings")
                        } else {
                            Text(latest.day, format: Date.FormatStyle(timeZone: .gmt).month().day())
                        }
                        if let delta = feed.delta {
                            if abs(delta) >= 0.005 {
                                Text(delta, format: .number.sign(strategy: .always()).precision(.fractionLength(2)))
                                    .foregroundStyle(delta > 0 ? Color.green : PanelStyle.coral)
                                    .fontWeight(.semibold).help("7-day change")
                            } else {
                                Text("±0").help("7-day change")
                            }
                        }
                        Spacer(minLength: 0)
                        chevron
                    }.font(.caption).foregroundStyle(.secondary)
                } else {
                    HStack {
                        if shop == .apple && monitor.loadingAppleRatings(for: product) {
                            ProgressView().controlSize(.small)
                        } else {
                            Text(shop == .play && monitor.config.bucketName.isEmpty ? String(appLocalized: "No report connected") : String(appLocalized: "No ratings yet"))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        chevron
                    }.frame(height: 54)
                }
            }
            .padding(.horizontal, 14).frame(maxWidth: .infinity).frame(height: 104)
            .background(LinearGradient(colors: [accent.opacity(0.04), accent.opacity(0.17)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(PanelButtonStyle(radius: 20))
        .panelSurface(radius: 20)
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(accent.opacity(expanded ? 0.65 : 0), lineWidth: 1.5))
        .overlay(alignment: .topTrailing) {
            if shop == .apple { regionMenu.padding(.trailing, 11).padding(.top, 11) }
        }
        .accessibilityHint(expanded ? String(appLocalized: "Hide trend") : String(appLocalized: "Show trend"))
    }

    private var chevron: some View {
        Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
            .rotationEffect(.degrees(expanded ? -180 : 0))
    }

    private var regionMenu: some View {
        let regions = feed.ratedRegions
        let name = locale.localizedString(forRegionCode: product.region) ?? product.region
        return Menu(Storefront.flag(product.region)) {
            ForEach(regions, id: \.self) { code in
                let title = Storefront.flag(code) + " " + (locale.localizedString(forRegionCode: code) ?? code)
                Button {
                    Task { await monitor.selectRegion(code, for: product.id) }
                } label: {
                    if code == product.region { Label(title, systemImage: "checkmark") }
                    else { Text(title) }
                }
            }
            if monitor.scanningRegions.contains(product.key(.apple)) {
                Text("Finding regions with ratings…")
            } else if feed.regionScan?.error != nil {
                Text("Couldn’t refresh regions")
            } else if regions.isEmpty {
                Text("No regions with ratings")
            }
        }
        .menuStyle(.borderlessButton).fixedSize()
        .disabled(!monitor.canSelectRegion)
        .accessibilityLabel("Rating region, \(name)")
        .help("\(name) · Change App Store rating region")
    }
}

private struct Sparkline: View {
    let samples: [Rating]
    let color: Color

    var body: some View {
        Canvas { context, size in
            guard let first = samples.first, let last = samples.last, first.day < last.day else { return }
            let low = samples.map(\.score).min()!
            let high = samples.map(\.score).max()!
            let range = max(high - low, 0.1)
            var line = Path()
            for sample in samples {
                let x = sample.day.timeIntervalSince(first.day) / last.day.timeIntervalSince(first.day)
                let y = 0.5 - (sample.score - (low + high) / 2) / range
                let point = CGPoint(x: 3 + x * (size.width - 6), y: 4 + y * (size.height - 8))
                if line.isEmpty { line.move(to: point) } else { line.addLine(to: point) }
            }
            guard let end = line.currentPoint else { return }
            context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            context.fill(Path(ellipseIn: CGRect(x: end.x - 2.8, y: end.y - 2.8, width: 5.6, height: 5.6)), with: .color(color))
            line.addLine(to: CGPoint(x: end.x, y: size.height))
            line.addLine(to: CGPoint(x: 3, y: size.height))
            context.fill(line, with: .linearGradient(Gradient(colors: [color.opacity(0.28), .clear]),
                                                     startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
        }.accessibilityHidden(true)
    }
}

private struct RatingDetail: View {
    @Environment(\.locale) private var locale
    let feed: Feed
    let shop: Shop
    let region: String
    private var hasNoRatings: Bool { shop == .apple && feed.emptyRegions?.contains(region) == true }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !hasNoRatings, let last = feed.ratings.last {
                HStack {
                    Text("Last 30 days")
                    if let delta = feed.delta { Text("· 7d \(delta, format: .number.sign(strategy: .always()).precision(.fractionLength(2)))") }
                    Spacer()
                    Text("As of \(last.day.formatted(Date.FormatStyle(timeZone: .gmt).locale(locale).year().month().day()))")
                }.foregroundStyle(.secondary).font(.caption)
                Chart(feed.trend) { row in
                    LineMark(x: .value("Date", row.day), y: .value("Rating", row.score))
                    PointMark(x: .value("Date", row.day), y: .value("Rating", row.score)).symbolSize(10)
                }
                .foregroundStyle(shop == .apple ? PanelStyle.gold : PanelStyle.jade)
                .chartXAxis(.hidden)
                .chartYScale(domain: yDomain)
                .frame(height: 76)
            }
            ViewThatFits(in: .horizontal) {
                HStack {
                    ratingCheck
                    Spacer()
                    reviewCheck
                }
                VStack(alignment: .leading, spacing: 4) {
                    ratingCheck
                    reviewCheck
                }
            }.font(.caption).foregroundStyle(.secondary)
        }.padding(14).panelSurface()
    }

    @ViewBuilder private var ratingCheck: some View {
        if let score = feed.scores.lastSuccess { Text("Ratings checked \(score.formatted(.relative(presentation: .named).locale(locale)))") }
    }

    @ViewBuilder private var reviewCheck: some View {
        if let date = feed.comments.lastSuccess { Text("Reviews checked \(date.formatted(.relative(presentation: .named).locale(locale)))") }
    }

    private var yDomain: ClosedRange<Double> {
        let scores = feed.trend.map(\.score)
        return max(0, (scores.min() ?? 0) - 0.15)...min(5, (scores.max() ?? 5) + 0.15)
    }
}
