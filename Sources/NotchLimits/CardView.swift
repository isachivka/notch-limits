import AppKit
import NotchLimitsCore
import SwiftUI

/// Cards of other programs: two in a row, button-only cards as narrow lines below.
struct CardsView: View {
    let server: CardServer
    let maxHeight: CGFloat
    @State private var height: CGFloat = 0

    var body: some View {
        ScrollView(.vertical, showsIndicators: height > maxHeight) {
            VStack(spacing: 10) {
                let cards = server.cards.filter { !$0.isStrip }
                ForEach(Array(stride(from: 0, to: cards.count, by: 2)), id: \.self) { i in
                    HStack(alignment: .top, spacing: 10) {
                        ForEach(cards[i..<min(i + 2, cards.count)]) { card in
                            CardView(card: card, act: act(card))
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(server.cards.filter(\.isStrip)) { card in
                    CardView(card: card, act: act(card))
                }
            }
            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(height, maxHeight))
    }

    private func act(_ card: Card) -> CardAction {
        { server.send($0, $1, to: card.id) }
    }
}

typealias CardAction = (_ item: String, _ value: ActionValue?) -> Void

extension Card.Tone {
    var color: Color {
        switch self {
        case .idle: Color(white: 0.72)
        case .ok: Color(red: 0.36, green: 0.84, blue: 0.54)
        case .warn: Palette.warm
        case .alert: Palette.hot
        }
    }
}

private struct CardView: View {
    let card: Card
    let act: CardAction

    /// The first toggle and the first plain menu sit in the title line.
    private var toggle: Card.Item? { card.items.first { $0.type == .toggle } }
    /// In a line a menu with a label is a pill of its own.
    private var menu: Card.Item? {
        card.items.first { $0.type == .menu && $0.detail == nil && !(card.isStrip && $0.label != nil) }
    }

    var body: some View {
        Group {
            if card.isStrip {
                HStack(spacing: 8) {
                    title.fixedSize()
                    if !card.status.isEmpty { status.padding(.leading, 4) }
                    Spacer(minLength: 4)
                    pills(card.items.filter { $0 != menu }).fixedSize()
                    if let menu { MoreMenu(item: menu, title: card.title, act: act) }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        title
                        Spacer(minLength: 4)
                        if let toggle { CardToggle(item: toggle, act: act) }
                        if let menu { MoreMenu(item: menu, title: card.title, act: act) }
                    }
                    if !card.status.isEmpty { status }
                    content
                }
                .padding(12)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .cardBackground()
    }

    private var title: some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(card.tone.color.opacity(0.18))
                if NSImage(systemSymbolName: card.icon, accessibilityDescription: nil) != nil {
                    Image(systemName: card.icon)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(card.tone.color)
                } else {
                    Text(card.icon).font(.system(size: 11)).lineLimit(1)
                }
            }
            .frame(width: 20, height: 20)
            Text(card.title)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(1)
        }
    }

    private var status: some View {
        HStack(spacing: 6) {
            Circle().fill(card.tone.color).frame(width: 6, height: 6)
            Text(card.status)
                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                .foregroundStyle(card.tone == .idle ? .white.opacity(0.62) : card.tone.color)
                .lineLimit(1)
        }
    }

    /// Everything not in the title line, neighbours of one kind kept together.
    @ViewBuilder private var content: some View {
        let rest = card.items.filter { $0 != toggle && $0 != menu }
        let rows = rest.filter { $0.detail != nil && ($0.type == .button || $0.type == .menu) }
        let buttons = rest.filter { $0.type == .button && $0.detail == nil }
        ForEach(Array(rest.enumerated()), id: \.offset) { _, item in
            switch item.type {
            case .text:
                Text(item.label ?? "")
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.62))
            case .slider:
                CardSlider(item: item, act: act)
            case .toggle:
                HStack {
                    Text(item.label ?? "").cardLabel()
                    Spacer(minLength: 4)
                    CardToggle(item: item, act: act)
                }
            case .divider:
                Rectangle().fill(.white.opacity(0.08)).frame(height: 1)
            case .button, .menu:
                EmptyView()
            }
        }
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 1) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, item in CardRow(item: item, act: act) }
            }
        }
        if !buttons.isEmpty { pills(buttons) }
    }

    private func pills(_ items: [Card.Item]) -> some View {
        HStack(spacing: 8) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                if item.type == .menu { PillMenu(item: item, act: act) } else { PillButton(item: item, act: act) }
            }
        }
    }
}

private struct PillButton: View {
    let item: Card.Item
    let act: CardAction
    @State private var hover = false

    var body: some View {
        let primary = item.primary ?? false
        Button { act(item.id ?? "", nil) } label: {
            Text(item.label ?? "")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(primary || hover ? 1 : 0.8))
                .lineLimit(1)
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(Capsule().fill(.white.opacity((primary ? 0.18 : 0.08) + (hover ? 0.06 : 0))))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(item.disabled ?? false)
        .onHover { hover = $0 }
    }
}

/// A pill that opens a menu, in a line.
private struct PillMenu: View {
    let item: Card.Item
    let act: CardAction
    @State private var hover = false

    var body: some View {
        Menu { MenuItems(items: item.items ?? [], act: act) } label: {
            HStack(spacing: 5) {
                Text(item.label ?? "").font(.system(size: 11, weight: .semibold, design: .rounded))
                Image(systemName: "chevron.down").font(.system(size: 7.5, weight: .bold)).opacity(0.7)
            }
            .foregroundStyle(.white.opacity(hover ? 1 : 0.8))
            .lineLimit(1)
            .padding(.horizontal, 10)
            .frame(height: 24)
            .background(Capsule().fill(.white.opacity(hover ? 0.14 : 0.08)))
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .disabled(item.disabled ?? false)
        .onHover { hover = $0 }
    }
}

/// A list line: a button, or a menu when the program has several things to offer.
private struct CardRow: View {
    let item: Card.Item
    let act: CardAction
    @State private var hover = false

    var body: some View {
        Group {
            if item.type == .menu {
                Menu { MenuItems(items: item.items ?? [], act: act) } label: { label }
                    .menuStyle(.button)
                    .menuIndicator(.hidden)
            } else {
                Button { act(item.id ?? "", nil) } label: { label }
            }
        }
        .buttonStyle(.plain)
        .disabled(item.disabled ?? false)
        .onHover { hover = $0 }
        .help(item.label ?? "")
    }

    private var label: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text(item.detail ?? "")
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.55))
                .frame(width: 40, alignment: .leading)
            Text(item.label ?? "")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(hover ? 1 : 0.88))
            Spacer(minLength: 0)
        }
        .lineLimit(1)
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(.white.opacity(hover ? 0.08 : 0))
                .padding(.horizontal, -5)
        )
        .contentShape(Rectangle())
    }
}

private struct MoreMenu: View {
    let item: Card.Item
    let title: String
    let act: CardAction
    @State private var hover = false

    var body: some View {
        Menu { MenuItems(items: item.items ?? [], act: act) } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white.opacity(0.75))
                .frame(width: 20, height: 20)
                .background(Circle().fill(.white.opacity(hover ? 0.16 : 0.08)))
                .contentShape(Circle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { hover = $0 }
        .accessibilityLabel("\(title): more")
    }
}

private struct MenuItems: View {
    let items: [Card.Item]
    let act: CardAction

    var body: some View {
        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
            let id = item.id ?? ""
            switch item.type {
            case .text: Text(item.label ?? "")
            case .divider: Divider()
            case .button: Button(item.label ?? "") { act(id, nil) }.disabled(item.disabled ?? false)
            case .toggle:
                Toggle(item.label ?? "", isOn: Binding(get: { item.on ?? false }, set: { act(id, .bool($0)) }))
                    .disabled(item.disabled ?? false)
            case .menu: Menu(item.label ?? "") { MenuItems(items: item.items ?? [], act: act) }
            case .slider: EmptyView()
            }
        }
    }
}

private struct CardToggle: View {
    let item: Card.Item
    let act: CardAction

    var body: some View {
        let on = item.on ?? false
        Button { act(item.id ?? "", .bool(!on)) } label: {
            Capsule()
                .fill(on ? Card.Tone.ok.color : .white.opacity(0.2))
                .frame(width: 28, height: 17)
                .overlay(alignment: on ? .trailing : .leading) {
                    Circle().fill(.white).padding(2)
                }
                .animation(.spring(response: 0.25, dampingFraction: 0.8), value: on)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(item.disabled ?? false)
        .help(item.label ?? "")
        .accessibilityLabel(item.label ?? "")
        .accessibilityValue(on ? "on" : "off")
    }
}

private struct CardSlider: View {
    let item: Card.Item
    let act: CardAction
    /// Position under the finger; cards that arrive meanwhile do not move the knob.
    @State private var dragged: Double?
    @State private var release: DispatchWorkItem?

    private static let knob: CGFloat = 14

    var body: some View {
        let low = item.min ?? 0, high = item.max ?? 1
        let value = min(high, max(low, dragged ?? item.value ?? low))
        VStack(spacing: 5) {
            HStack {
                Text(item.label ?? "").cardLabel()
                Spacer(minLength: 4)
                Text(item.text ?? "")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.9))
            }
            GeometryReader { geo in
                let track = geo.size.width - Self.knob
                let x = track * (value - low) / (high - low)
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.12)).frame(height: 5)
                    Capsule().fill(.white.opacity(0.85)).frame(width: x + Self.knob / 2, height: 5)
                    Circle().fill(.white).frame(width: Self.knob, height: Self.knob).offset(x: x)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { move(to: ($0.location.x - Self.knob / 2) / track, low, high) }
                        .onEnded { _ in letGo() }
                )
            }
            .frame(height: Self.knob)
        }
        .opacity(item.dim ?? false ? 0.45 : 1)
        .disabled(item.disabled ?? false)
        .accessibilityElement()
        .accessibilityLabel(item.label ?? "")
        .accessibilityValue(item.text ?? "")
        .accessibilityAdjustableAction { direction in
            let step = item.step ?? (high - low) / 20
            let next = min(high, max(low, value + (direction == .increment ? step : -step)))
            act(item.id ?? "", .number(next))
        }
    }

    private func move(to fraction: Double, _ low: Double, _ high: Double) {
        release?.cancel()
        var next = low + min(1, max(0, fraction)) * (high - low)
        if let step = item.step { next = min(high, low + ((next - low) / step).rounded() * step) }
        guard next != dragged else { return }
        dragged = next
        act(item.id ?? "", .number(next))
    }

    /// Give the program a moment to send the new value, or the knob would jump back.
    private func letGo() {
        let work = DispatchWorkItem { dragged = nil }
        release = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }
}

private extension Text {
    func cardLabel() -> some View {
        font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundStyle(.white.opacity(0.75))
    }
}

extension View {
    func cardBackground() -> some View {
        background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(LinearGradient(colors: [.white.opacity(0.075), .white.opacity(0.03)],
                                     startPoint: .top, endPoint: .bottom))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(.white.opacity(0.07), lineWidth: 1)
        )
    }
}
