import QuotaCore
import SwiftUI

struct SettingsPanel: View {
    @ObservedObject var store: Store
    private var ui: UILanguage { store.ui }
    let preview: () -> Void
    let close: () -> Void
    private var selected: Service { store.selected }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Signal()
                Text(ui[.title]).font(.system(size: 17, weight: .semibold)).crisp()
                Spacer()
                HStack(spacing: 7) {
                    Image(systemName: "globe").foregroundStyle(Color.muted).accessibilityHidden(true)
                    GlassSelector(
                        values: LanguagePreference.allCases,
                        selection: Binding(get: { store.choice }, set: { store.language = $0 }),
                        spokenTitle: { ui.option($0) }
                    ) { ui.option($0, compact: true) }
                    .frame(width: 218)
                }
                .accessibilityElement(children: .contain).accessibilityLabel(ui[.language])
                .help(ui[.language])
                Button(action: store.manualRefresh) {
                    Label(ui[store.refreshing ? .loading : .refresh], systemImage: "arrow.clockwise")
                }.buttonStyle(GlassAction()).disabled(store.refreshing)
                    .frame(width: ui == .english ? 140 : 104, alignment: .trailing)
            }
            HStack(alignment: .top, spacing: 14) {
                VStack(spacing: 5) {
                    ForEach(store.order) { s in
                        HStack(spacing: 10) {
                            Toggle(
                                "",
                                isOn: Binding(get: { store.isEnabled(s) }, set: { store.setEnabled(s, $0) })
                            )
                            .labelsHidden().toggleStyle(.checkbox).accessibilityLabel(ui.show(s))
                            Button {
                                store.selected = s
                            } label: {
                                HStack(spacing: 8) {
                                    Badge(service: s, size: 26)
                                    Text(s.rawValue).font(.system(size: 12, weight: .medium)).crisp()
                                    Spacer(minLength: 0)
                                    if store.detected(s) {
                                        Circle().fill(s.tint).frame(width: 5, height: 5)
                                    }
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                        .padding(.horizontal, 11).frame(height: 42)
                        .background {
                            if s == selected {
                                Capsule().fill(s.tint.opacity(0.18)).glass(22, tint: s.tint, lift: 0.92)
                            }
                        }
                    }
                    GlassDivider().padding(.vertical, 4)
                    HStack(spacing: 8) {
                        Button {
                            store.move(selected, by: -1)
                        } label: {
                            Image(systemName: "arrow.up")
                        }
                        .disabled(selected == store.order.first).help(ui[.moveUp]).accessibilityLabel(
                            ui[.moveUp])
                        Button {
                            store.move(selected, by: 1)
                        } label: {
                            Image(systemName: "arrow.down")
                        }
                        .disabled(selected == store.order.last).help(ui[.moveDown]).accessibilityLabel(
                            ui[.moveDown])
                        Spacer()
                        HStack(spacing: 5) {
                            Circle().fill(Service.codex.tint).frame(width: 5, height: 5)
                            Text(ui[.detected]).font(.system(size: 11, weight: .medium)).foregroundStyle(
                                Color.muted)
                        }.help(ui[.detectionHint])
                    }.padding(.horizontal, 5).buttonStyle(GlassAction())
                }.padding(10).frame(width: 210, height: 398).glass(16)
                SourceEditor(store: store, service: selected).id(selected)
            }
            GlassControls(store: store)
            footer
        }.padding(.horizontal, 20).padding(.vertical, 18).frame(width: 700).shell(store.optics)
            .environment(\.locale, ui.locale)
    }

    var footer: some View {
        HStack(spacing: 8) {
            Button(ui[store.preview ? .endPreview : .previewFour], action: preview).buttonStyle(
                GlassAction())
            Spacer(minLength: 0)
            Toggle(ui[.desktopWidget], isOn: $store.desktopVisible)
                .toggleStyle(.switch).accessibilityLabel(ui[.desktopWidget]).controlSize(.small)
                .font(.system(size: 11, weight: .medium))
            Button {
                store.pinned.toggle()
            } label: {
                Image(systemName: store.pinned ? "pin.fill" : "pin")
            }.buttonStyle(GlassAction())
                .help(ui[store.pinned ? .desktop : .floating])
                .accessibilityLabel(ui[store.pinned ? .desktop : .floating])
            Spacer(minLength: 0)
            Toggle(ui[.login], isOn: Binding(get: { store.launchAtLogin }, set: store.setLoginItem))
                .toggleStyle(.switch).accessibilityLabel(ui[.login]).controlSize(.small).font(
                    .system(size: 11, weight: .medium))
            Spacer(minLength: 0)
            Toggle(ui[.autoRefresh], isOn: $store.autoRefreshEnabled)
                .toggleStyle(.switch).controlSize(.small).font(.system(size: 11, weight: .medium))
                .help(ui[.autoRefreshHint])
            Spacer(minLength: 0)
            Button(ui[.done], action: close).buttonStyle(GlassAction(tint: .blue)).keyboardShortcut(
                .defaultAction)
        }.lineLimit(1)
    }
}

private struct GlassControls: View {
    @ObservedObject var store: Store
    private var ui: UILanguage { store.ui }

    var body: some View {
        HStack(spacing: ui == .english ? 12 : 19) {
            VStack(alignment: .leading, spacing: 9) {
                Label(ui[.tune], systemImage: "slider.horizontal.3")
                    .font(.system(size: 12, weight: .semibold)).crisp()
                GlassSelector(
                    values: LiquidGlassStyle.allCases,
                    selection: Binding(get: { store.appearance }, set: { store.glass = $0 })
                ) { ui.style($0) }
            }.frame(width: ui == .english ? 221 : 185)
            Rectangle().fill(.white.opacity(0.16)).frame(width: 0.5, height: 46)
            adjustment(ui[.transparency], \.transparency, tint: Color(rgb: 0x65DDDB))
            adjustment(ui[.specular], \.specular, tint: Color(rgb: 0xA6BDFF))
            Button(ui[.restore], action: store.restoreGlass)
                .buttonStyle(GlassAction()).fixedSize().help(ui[.restoreHint])
        }.padding(.horizontal, 16).frame(height: 78).glass(16)
    }

    private func adjustment(_ label: String, _ key: WritableKeyPath<GlassTuning, Double>, tint: Color)
        -> some View
    {
        let value = Binding(
            get: { store.optics[keyPath: key] },
            set: { store.tuning[keyPath: key] = $0 })
        return VStack(spacing: 11) {
            HStack {
                Text(label)
                Spacer()
                Text("\(Int(value.wrappedValue))%").monospacedDigit().foregroundStyle(tint)
            }.font(.system(size: 11.5, weight: .semibold)).crisp()
            GlassSlider(label: label, tint: tint, value: value).frame(height: 22)
        }.frame(maxWidth: .infinity)
    }
}

// Keep native mouse, keyboard and accessibility tracking, including in a borderless panel.
private struct GlassSlider: NSViewRepresentable {
    let label: String
    let tint: Color
    @Binding var value: Double

    final class Cell: NSSliderCell {
        var accent = NSColor.controlAccentColor
        override func drawBar(inside rect: NSRect, flipped: Bool) {
            var track = NSRect(x: rect.minX, y: rect.midY - 2, width: rect.width, height: 4)
            NSColor.white.withAlphaComponent(0.21).setFill()
            NSBezierPath(roundedRect: track, xRadius: 2, yRadius: 2).fill()
            track.size.width = knobRect(flipped: flipped).midX - track.minX
            accent.setFill()
            NSBezierPath(roundedRect: track, xRadius: 2, yRadius: 2).fill()
        }

        override func drawKnob(_ rect: NSRect) {
            let centerY = barRect(flipped: controlView?.isFlipped ?? false).midY
            let disc = NSRect(x: rect.midX - 7, y: centerY - 7, width: 14, height: 14)
            accent.withAlphaComponent(0.28).setFill()
            NSBezierPath(ovalIn: disc.insetBy(dx: -2, dy: -2)).fill()
            (isHighlighted ? accent : NSColor.white).setFill()
            NSBezierPath(ovalIn: disc).fill()
        }
    }

    final class Coordinator: NSObject {
        var value: Binding<Double>
        init(_ value: Binding<Double>) { self.value = value }
        @objc func changed(_ slider: NSSlider) {
            let next = slider.doubleValue.rounded()
            if value.wrappedValue != next { value.wrappedValue = next }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator($value) }

    func makeNSView(context: Context) -> NSSlider {
        let slider = NSSlider()
        slider.cell = Cell()
        slider.minValue = 0
        slider.maxValue = 100
        slider.isContinuous = true
        slider.target = context.coordinator
        slider.action = #selector(Coordinator.changed(_:))
        return slider
    }

    func updateNSView(_ slider: NSSlider, context: Context) {
        context.coordinator.value = $value
        (slider.cell as? Cell)?.accent = NSColor(tint)
        slider.doubleValue = value
        slider.setAccessibilityLabel(label)
        slider.setAccessibilityValueDescription("\(Int(value))%")
    }
}

private struct SourceEditor: View {
    @ObservedObject var store: Store
    private var ui: UILanguage { store.ui }
    let service: Service
    var config: Calibration { store.config(service) }
    var body: some View {
        VStack(alignment: .leading, spacing: service.periods.count > 2 ? 9 : 14) {
            HStack(spacing: 10) {
                Badge(service: service, size: 34)
                VStack(alignment: .leading, spacing: 4) {
                    Text(service.rawValue).font(.system(size: 16, weight: .semibold)).crisp()
                    Text(store.registry.providers[service]?.method(in: ui) ?? "").foregroundStyle(Color.muted)
                        .font(
                            .system(size: 11, weight: .medium)
                        ).lineLimit(1).minimumScaleFactor(0.90).crisp()
                }
                Spacer(minLength: 0)
                if config.enabled == nil {
                    HStack(spacing: 5) {
                        Circle().fill(Service.codex.tint.opacity(0.76)).frame(width: 4, height: 4)
                        Text(ui[.autoShow]).font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.muted).crisp()
                    }.help(ui[.visibilityHint])
                } else {
                    Button(ui[.resetShow]) { store.setEnabled(service, nil) }.buttonStyle(GlassAction())
                        .fixedSize().help(ui[.visibilityHint])
                }
            }
            GlassSelector(
                values: [true, false],
                selection: Binding(
                    get: { config.automatic },
                    set: { enabled in
                        var c = config
                        c.automatic = enabled
                        store.save(service, c)
                    })
            ) { ui[$0 ? .automatic : .manualOnly] }
            VStack(spacing: service.periods.count > 2 ? 8 : 10) {
                HStack {
                    Text(ui[.current])
                    Spacer()
                    Text(ui[.sampled])
                }.font(.system(size: 11, weight: .medium)).foregroundStyle(Color.muted)
                ForEach(service.periods) { p in
                    let (value, source) = store.current(service, p)
                    HStack(spacing: 8) {
                        Text(ui.period(p, for: service)).frame(width: periodWidth, alignment: .leading)
                        Text(value.map { "\($0.remaining)%" } ?? "—").foregroundStyle(service.tint)
                            .fontWeight(.semibold)
                        Spacer()
                        Text(value == nil ? ui[.missing] : ui.source(source))
                        if value != nil, source != .manual, let snap = store.live[service]?.snapshot {
                            Text(
                                ui.timestamp(
                                    value?.sampled ?? snap.observed, calendar: store.calendar, sampled: true)
                            )
                            .foregroundStyle(Color.muted)
                        }
                    }.font(.system(size: 11.5, weight: .medium)).monospacedDigit().frame(height: 18)
                }
            }.crisp().padding(.horizontal, 14).padding(.vertical, 12).background(
                .black.opacity(0.09), in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            ).glass(14)
            GlassDivider()
            Text(ui[config.automatic ? .fallback : .manual]).font(.system(size: 13, weight: .semibold))
            Text(ui[config.automatic ? .fallbackHint : .manualHint])
                .font(.system(size: 11.5, weight: .medium)).foregroundStyle(Color.muted).crisp()
            ForEach(service.periods) { editor($0) }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.vertical, 14).frame(maxWidth: .infinity).frame(height: 398)
        .glass(16, tint: service.tint, lift: 0.54)
    }

    private var periodWidth: CGFloat {
        guard ui == .english else { return 32 }
        switch service {
        case .copilot: return 79
        case .opencode, .cursor, .gemini: return 53
        default: return 32
        }
    }

    private func editor(_ period: Period) -> some View {
        let enabled = config.values[period] != nil
        let sample = config.values[period] ?? store.current(service, period).0
        let value = sample ?? Reading(0, nil)
        let fallback = store.clock.addingTimeInterval(period.duration)
        let reset = value.reset ?? fallback
        func update(_ reading: Reading?) {
            var copy = config
            copy.values[period] = reading
            store.save(service, copy)
        }
        return HStack(spacing: 6) {
            Toggle(
                ui.period(period, for: service),
                isOn: Binding(
                    get: { enabled },
                    set: { on in
                        update(on ? Reading(Double(value.remaining), reset > Date() ? reset : fallback) : nil)
                    })
            ).toggleStyle(.checkbox).frame(width: periodWidth + 26, alignment: .leading)
            HStack(spacing: 3) {
                if enabled {
                    GlassSlider(
                        label: ui.period(period, for: service) + " · " + ui[.remaining], tint: service.tint,
                        value: Binding(get: { Double(value.remaining) }, set: { update(Reading($0, reset)) })
                    ).frame(width: 72, height: 22)
                } else {
                    Capsule().fill(.white.opacity(0.13)).frame(width: 72, height: 4)
                        .overlay(alignment: .leading) {
                            Capsule().fill(Color.muted.opacity(0.6)).frame(
                                width: 0.72 * CGFloat(value.remaining), height: 4)
                        }
                }
                Text(sample.map { "\($0.remaining)%" } ?? "—").monospacedDigit().frame(
                    width: 41, alignment: .trailing
                ).foregroundStyle(enabled ? service.tint : Color.muted)
            }
            Spacer(minLength: 1)
            if enabled {
                DatePicker(
                    "",
                    selection: Binding(get: { reset }, set: { update(Reading(Double(value.remaining), $0)) }),
                    displayedComponents: [.date, .hourAndMinute]
                )
                .labelsHidden().datePickerStyle(.field).fixedSize()
                .accessibilityLabel(ui.period(period, for: service) + " · " + ui[.resetTime])
                .id(ui)
            } else if let date = value.reset {
                Text(ui.timestamp(date, calendar: store.calendar))
                    .monospacedDigit()
            } else {
                Text(ui[.unset]).foregroundStyle(Color.muted)
            }
        }
        .font(.system(size: 11.5, weight: .medium))
        .frame(height: 22)
        .tint(service.tint)
        .opacity(enabled ? 1 : 0.46)
    }
}
