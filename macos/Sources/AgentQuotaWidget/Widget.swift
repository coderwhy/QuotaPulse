import QuotaCore
import SwiftUI

struct Widget: View {
    @ObservedObject var store: Store
    let showSettings: () -> Void
    let updateFrames: ([Service: CGRect]) -> Void
    let selectAgent: (Service) -> Void
    let togglePin: (() -> Void)?
    private var isPopup: Bool { togglePin == nil }
    @State private var hovering = false

    private var showTools: Bool {
        isPopup || store.captureHover || store.spinning
            || (hovering && !CommandLine.arguments.contains("--capture"))
    }
    var body: some View {
        let ui = store.ui
        let agents = store.visible
        let content = VStack(spacing: WidgetLayout.cardSpacing) {
            ForEach(agents) { service in
                let card = Telemetry(store: store, service: service, open: { selectAgent(service) })
                if isPopup {
                    card.contentShape(Rectangle()).onTapGesture(count: 2) { selectAgent(service) }
                } else {
                    card
                }
            }
        }
        let height = WidgetLayout.cardsHeight(periods: agents.map { store.periods($0).count })
        let horizon = store.horizon
        let allowed = WidgetLayout.availableHeight(
            limit: isPopup ? store.popupMaxHeight : store.maxHeight, resets: horizon.summary.count)
        return VStack(spacing: 0) {
            HStack(spacing: 7) {
                Signal()
                Text("Quota Pulse").font(.system(size: 13, weight: .semibold)).tracking(-0.15).crisp()
                Text(store.preview ? ui[.preview] : ui.count(agents.count))
                    .font(.system(size: 9.5, weight: .medium)).tracking(0.15)
                    .foregroundStyle(store.preview ? Service.claude.tint : Color.muted)
                    .crisp().padding(.horizontal, 7).frame(height: 17).glass(8.5, lift: 0.75)
                Spacer(minLength: 0)
                ZStack(alignment: .trailing) {
                    Text(ui[.left]).font(.system(size: 10, weight: .medium)).foregroundStyle(Color.muted)
                        .fixedSize().crisp().opacity(showTools ? 0 : 1)
                    HStack(spacing: 1) {
                        HoverTool(
                            symbol: "arrow.clockwise", label: ui[.refresh], action: store.manualRefresh,
                            spinning: store.spinning
                        ).disabled(store.refreshing)
                        tool(isPopup ? "gearshape" : "slider.horizontal.3", ui[.settings], showSettings)
                        if let togglePin {
                            tool(
                                store.pinned ? "pin.fill" : "pin", ui[store.pinned ? .unpin : .pin], togglePin
                            )
                        }
                    }.padding(2).background(.black.opacity(0.12), in: Capsule()).glass(13, lift: 1)
                        .opacity(showTools ? 1 : 0).allowsHitTesting(showTools)
                }
            }.lineLimit(1).frame(height: WidgetLayout.headerLine)
                .padding(.bottom, WidgetLayout.headerGap)
            if agents.isEmpty {
                Text(ui[.enable]).foregroundStyle(Color.muted).frame(height: 74)
            } else if height > allowed {
                ScrollView { content }.frame(height: allowed)
            } else {
                content
            }
            HorizonView(horizon: horizon, calendar: store.calendar, ui: ui)
        }
        .padding(WidgetLayout.inset)
        .frame(width: WidgetLayout.width)
        .shell(store.optics)
        .coordinateSpace(name: "widget")
        .onPreferenceChange(CardFrames.self, perform: updateFrames)
        .environment(\.locale, ui.locale)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.17), value: showTools)
    }
    private func tool(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        HoverTool(symbol: symbol, label: label, action: action)
    }
}

private struct HoverTool: View {
    let symbol: String
    let label: String
    let action: () -> Void
    var spinning = false
    @State private var angle = 0.0
    @State private var active = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white)
                .crisp()
                .rotationEffect(.degrees(angle))
                .frame(width: 24, height: 22).contentShape(Capsule())
                .background {
                    Capsule().fill(Color(rgb: 0x5989CF).opacity(0.38)).glass(14, lift: 0.9)
                        .opacity(active ? 1 : 0)
                }
        }.buttonStyle(.plain).help(label).accessibilityLabel(label)
            .task(id: spinning) {
                guard spinning else { return }
                repeat {
                    withAnimation(.linear(duration: 0.7)) { angle += 360 }
                    try? await Task.sleep(nanoseconds: 700_000_000)
                } while !Task.isCancelled
            }
            .onHover { active = $0 }
            .animation(.easeOut(duration: 0.12), value: active)
    }
}

// These frames are in the widget's own top-left coordinates, after scrolling.
struct CardFrames: PreferenceKey {
    static let defaultValue: [Service: CGRect] = [:]
    static func reduce(value: inout [Service: CGRect], nextValue: () -> [Service: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, latest in latest })
    }
}

private struct Telemetry: View {
    @ObservedObject var store: Store
    let service: Service
    let open: () -> Void
    var body: some View {
        let ui = store.ui
        let periods = store.periods(service)
        let labelWidth = periods.map { WidgetLayout.labelWidth($0, ui: ui) }.max() ?? 24
        let origin = store.source(service)
        return HStack(spacing: WidgetLayout.badgeGap) {
            Badge(service: service, size: WidgetLayout.badge)
            VStack(spacing: WidgetLayout.rowGap) {
                HStack(spacing: 5) {
                    Text(service.rawValue).font(.system(size: 12, weight: .semibold)).fixedSize()
                    Circle().fill(
                        periods.isEmpty ? Color.muted : service.tint
                    )
                    .frame(width: 5, height: 5).shadow(color: service.tint.opacity(0.45), radius: 3)
                    Spacer(minLength: 2)
                    if !store.preview {
                        let warning = store.warning(service)
                        if !periods.isEmpty || store.fetching.contains(service) {
                            ViewThatFits(in: .horizontal) {
                                Text(origin).fixedSize()
                                Image(systemName: "info.circle").accessibilityLabel(origin)
                            }
                            .font(.system(size: 10, weight: .medium)).foregroundStyle(Color.muted)
                            .help(origin)
                        }
                        if let warning {
                            Circle().fill(Color(rgb: 0xF5BD69)).frame(width: 5, height: 5)
                                .padding(.vertical, 5).contentShape(Rectangle())
                                .accessibilityLabel(warning).help(warning)
                        }
                    }
                    if periods.contains(where: { (store.reading(service, $0)?.remaining ?? 100) <= 20 }) {
                        HStack(spacing: 4) {
                            Image(systemName: "exclamationmark.circle")
                            Text(ui[.low])
                        }
                        .font(.system(size: 10, weight: .medium)).foregroundStyle(Color(rgb: 0xFFB39B))
                        .fixedSize()
                    }
                }.lineLimit(1).crisp().frame(height: WidgetLayout.row)
                    .padding(.bottom, WidgetLayout.titleGap - WidgetLayout.rowGap)
                if periods.isEmpty {
                    Button(ui[.calibrate], action: open)
                        .buttonStyle(.plain).font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.muted).frame(
                            maxWidth: .infinity, minHeight: WidgetLayout.row, alignment: .leading)
                }
                ForEach(periods) { p in
                    if let reading = store.reading(service, p) {
                        let low = reading.remaining <= 20
                        let tint = low ? Color(rgb: 0xFFA18E) : service.tint
                        let manual = !store.preview && store.current(service, p).1 == .manual
                        HStack(spacing: WidgetLayout.columnGap) {
                            Text(ui.period(p, for: service)).lineLimit(1).font(
                                .system(size: 10, weight: .semibold)
                            )
                            .foregroundStyle(Color.muted).crisp().frame(
                                width: labelWidth, alignment: .leading)
                            Meter(value: reading.remaining, tint: low ? Color(rgb: 0xFF776B) : tint).frame(
                                height: WidgetLayout.meterHeight)
                            Text("\(reading.remaining)%")
                                .font(.system(size: 11, weight: .semibold)).foregroundStyle(tint)
                                .crisp().frame(width: WidgetLayout.percentWidth, alignment: .trailing)
                            Text(ui.countdown(reading, at: store.now))
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.white)
                                .lineLimit(1).minimumScaleFactor(0.85).crisp().frame(
                                    width: WidgetLayout.countdownWidth, alignment: .trailing
                                )
                        }.lineLimit(1).frame(height: WidgetLayout.row)
                            .overlay(alignment: .leading) {
                                if manual {
                                    Image(systemName: "pencil").font(.system(size: 9)).offset(x: -10)
                                        .accessibilityHidden(true)
                                }
                            }
                            .help(store.preview ? ui[.preview] : ui.source(store.current(service, p).1))
                    }
                }
            }
        }
        .monospacedDigit().padding(.horizontal, WidgetLayout.cardInset).padding(.vertical, WidgetLayout.cardPadding)
        .glass(16, tint: service.tint, lift: 0.63)
        .background {
            GeometryReader { geometry in
                Color.clear.preference(
                    key: CardFrames.self, value: [service: geometry.frame(in: .named("widget"))])
            }
        }
    }
}

private struct Meter: View {
    let value: Int
    let tint: Color

    var body: some View {
        Canvas { context, size in
            let h = size.height
            let gap = WidgetLayout.segmentGap
            let width = (size.width - 9 * gap) / 10
            func vertical(_ colors: [Color]) -> GraphicsContext.Shading {
                .linearGradient(Gradient(colors: colors), startPoint: .zero, endPoint: CGPoint(x: 0, y: h))
            }
            for index in 0..<10 {
                let x = CGFloat(index) * (width + gap)
                let track = CGRect(x: x, y: 0, width: width, height: h)
                let groove = Path(roundedRect: track.insetBy(dx: 0.25, dy: 0.25), cornerRadius: 2)
                context.fill(groove, with: vertical([.white.opacity(0.09), .white.opacity(0.18)]))
                context.stroke(
                    groove,
                    with: vertical([.white.opacity(0.18), .white.opacity(0.1), .white.opacity(0.32)]),
                    lineWidth: 0.5)
                let amount = min(1, max(0, CGFloat(value - index * 10) / 10))
                guard amount > 0 else { continue }
                let rect = CGRect(x: x, y: 0, width: width * amount, height: h)
                let gel = Path(roundedRect: rect, cornerRadius: min(2, rect.width / 2))
                context.fill(gel, with: vertical([tint, tint.opacity(0.80), tint]))
                context.fill(
                    gel, with: vertical([.white.opacity(0.5), .clear, .black.opacity(0.08), .clear]))
                context.stroke(gel, with: vertical([.white.opacity(0.7), .clear, tint]), lineWidth: 0.5)
                if rect.width > 3 {
                    let light = CGRect(x: x + 1.25, y: 1, width: rect.width - 2.5, height: 0.85)
                    context.fill(
                        Path(roundedRect: light, cornerRadius: 0.4), with: .color(.white.opacity(0.48)))
                }
            }
        }.accessibilityHidden(true)
    }
}

private struct HorizonView: View {
    let horizon: Horizon
    let calendar: Calendar
    let ui: UILanguage
    func dateString(_ date: Date) -> String { ui.date(date, calendar: calendar) }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: "calendar.badge.clock").foregroundStyle(Color.muted).accessibilityHidden(
                    true)
                Text(ui[.timeline]).font(.system(size: 11.5, weight: .semibold))
                Spacer()
                Text("\(dateString(horizon.days[0].date))   →   \(dateString(horizon.days[7].date))")
                    .font(.system(size: 10, weight: .medium)).foregroundStyle(Color.muted)
            }.font(.system(size: 12)).crisp().padding(.top, 2).frame(height: WidgetLayout.dateHeader)
            HStack(spacing: WidgetLayout.dayGap) {
                ForEach(horizon.days, id: \.date) { day in
                    let today = day.date == horizon.days.first?.date
                    VStack(spacing: 2.5) {
                        Text(ui.weekday(day.date, today: horizon.days[0].date, calendar: calendar))
                            .font(.system(size: 9, weight: .semibold)).foregroundStyle(
                                today ? .white : Color.muted)
                        Text("\(calendar.component(.day,from:day.date))")
                            .font(.system(size: 12, weight: today ? .bold : .semibold))
                        VStack(spacing: 1) {
                            let dense = day.events.count > 6
                            let size: CGFloat = dense ? 2.5 : 4
                            let columns = dense ? 8 : 6
                            if day.events.isEmpty {
                                Circle().fill(.white.opacity(0.15)).frame(width: 3, height: 3)
                            }
                            ForEach(Array(stride(from: 0, to: day.events.count, by: columns)), id: \.self) {
                                start in
                                HStack(spacing: dense ? 1 : 1.25) {
                                    ForEach(start..<min(start + columns, day.events.count), id: \.self) {
                                        index in
                                        Circle().fill(day.events[index].service.tint).frame(
                                            width: size, height: size)
                                    }
                                }
                            }
                        }.frame(height: 6)
                    }
                    .frame(maxWidth: .infinity).frame(height: WidgetLayout.calendar)
                    .crisp()
                    .calendarGlass(today: today)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(ui.weekday(day.date, today: horizon.days[0].date, calendar: calendar))
                    .accessibilityAddTraits(.isStaticText)
                    .accessibilityValue(ui.dayDetails(day, calendar: calendar))
                    .help(ui.dayDetails(day, calendar: calendar))
                }
            }
            GlassDivider().frame(height: WidgetLayout.divider)
            if horizon.upcoming.isEmpty {
                Text(ui[.noResets]).font(.caption).foregroundStyle(Color.muted).frame(height: WidgetLayout.resetRow)
            }
            ForEach(Array(horizon.summary.enumerated()), id: \.offset) { index, e in
                HStack(spacing: 7) {
                    Capsule().fill(e.service.tint).frame(width: 3.5, height: 10)
                    Text(e.service.rawValue).font(.system(size: 10.5, weight: .medium))
                    Text(ui.period(e.period, for: e.service)).foregroundStyle(Color.muted).font(
                        .system(size: 10, weight: .semibold))
                    Spacer()
                    Text(
                        calendar.isDate(e.date, inSameDayAs: horizon.days[0].date)
                            ? ui[.today] : dateString(e.date)
                    )
                    .foregroundStyle(Color.muted)
                    Text(ui.time(e.date, calendar: calendar))
                        .font(.system(size: 10.5, weight: .semibold)).frame(width: 36, alignment: .trailing)
                }.font(.system(size: 10, weight: .medium)).crisp().frame(height: WidgetLayout.resetRow)
                    .padding(.top, index > 0 ? WidgetLayout.resetGap : 0)
                    .overlay(alignment: .top) {
                        if index > 0 { GlassDivider().opacity(0.44).frame(height: WidgetLayout.resetGap) }
                    }
            }
        }.lineLimit(1).monospacedDigit()
    }
}
