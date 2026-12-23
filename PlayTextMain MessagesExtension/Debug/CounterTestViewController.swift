//
//  CounterTestViewController.swift
//  PlayTextMain MessagesExtension
//
//  DEBUG-only screens for the simultaneous-send experiment (`CounterCard`):
//  the counter with +1 and Send, live for everyone at once, and its bubble.
//  Delete this file, `CounterTest.swift` with its tests, and the "Counter
//  test" blocks in `MessagesViewController` and `SettingsView` when the
//  experiment is over.
//

#if DEBUG
import SwiftUI
import UIKit
import PlayTextCore
import PlayTextUI

@MainActor @Observable
final class CounterTestModel {
    /// The card this phone would build its next send on.
    private(set) var card: CounterCard
    /// Taps not sent yet.
    var pending = 0
    var isSending = false
    var sendFailed = false
    private(set) var sightings: [CounterLog.Sighting] = []

    let me = CounterCard.tag(for: PlayerIdentity.token)

    init(card: CounterCard) {
        self.card = card
        reload()
    }

    var seen: [CounterCard] { sightings.map(\.card) }
    var merged: [String: Int] { CounterCard.mergedTaps(seen + [card]) }
    var collisions: Int { CounterCard.collisions(in: seen) }

    func show(_ card: CounterCard) {
        self.card = card
        reload()
    }

    /// Bubbles record their own sightings while this screen is open.
    func reload() {
        sightings = CounterLog.sightings(test: card.test)
    }
}

struct CounterTestView: View {
    let model: CounterTestModel
    let onSend: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let theme = Theme.current
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Counter: \(model.card.total)")
                    .font(.theme(.title, dynamicTypeSize))
                    .accessibilityAddTraits(.isHeader)

                HStack(spacing: 12) {
                    button("+1", face: theme.surfaceSunken, ledge: theme.line, ink: theme.ink) {
                        model.pending += 1
                    }
                    button(model.isSending ? "Sending" : "Send +\(model.pending)",
                           face: theme.brand, ledge: theme.brandLedge, ink: theme.onAccent, action: onSend)
                        .disabled(model.pending == 0 || model.isSending)
                        .opacity(model.pending == 0 || model.isSending ? 0.5 : 1)
                }

                if model.sendFailed {
                    Text("Messages refused the send. Tap Send again.")
                        .font(.theme(.body, dynamicTypeSize))
                        .foregroundStyle(Color(uiColor: theme.danger))
                }

                VStack(alignment: .leading, spacing: 6) {
                    line("Counter on this card", "\(model.card.total)")
                    line("Taps on this card", describe(model.card.taps))
                    line("Taps merged on this phone", describe(model.merged))
                    line("Collisions seen", "\(model.collisions)")
                }

                HStack {
                    Text("Cards this phone saw, newest first")
                    Spacer()
                    Button("Refresh") { model.reload() }
                }
                .font(.theme(.caption, dynamicTypeSize))

                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(model.sightings.reversed().enumerated()), id: \.offset) { _, sighting in
                        Text(describe(sighting))
                            .font(.theme(.caption, dynamicTypeSize))
                            .foregroundStyle(Color(uiColor: theme.inkMuted))
                    }
                }
            }
            .foregroundStyle(Color(uiColor: theme.ink))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(theme.metrics.margin)
        }
        .background(FeltBackground().ignoresSafeArea())
    }

    private func button(_ title: String, face: UIColor, ledge: UIColor, ink: UIColor,
                        action: @escaping () -> Void) -> some View {
        let theme = Theme.current
        return Button(action: action) {
            Text(title)
                .font(.theme(.button, dynamicTypeSize))
                .foregroundStyle(Color(uiColor: ink))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: theme.metrics.buttonHeight)
        }
        .buttonStyle(LedgeButtonStyle(face: face, ledge: ledge, cornerRadius: theme.radius.button))
    }

    private func line(_ label: String, _ value: String) -> some View {
        Text("\(label): \(value)")
            .font(.theme(.body, dynamicTypeSize))
            .fixedSize(horizontal: false, vertical: true)
    }

    private func name(_ tag: String) -> String {
        tag == model.me ? "me" : tag
    }

    /// "7 (me 3, 1A2B 4)"
    private func describe(_ taps: [String: Int]) -> String {
        let total = taps.values.reduce(0, +)
        guard !taps.isEmpty else { return "\(total)" }
        let parts = taps.sorted { $0.key < $1.key }.map { "\(name($0.key)) \($0.value)" }
        return "\(total) (\(parts.joined(separator: ", ")))"
    }

    /// "14:02:31.4 received: 7 from 1A2B, card Xk3, built on Pq9"
    private func describe(_ sighting: CounterLog.Sighting) -> String {
        let card = sighting.card
        let parent = card.parent.map { ", built on \($0.prefix(3))" } ?? ""
        let time = Self.time.string(from: sighting.date)
        return "\(time) \(sighting.source.rawValue): \(card.total) from \(name(card.sender)), card \(card.id.prefix(3))\(parent)"
    }

    private static let time: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.S"
        return formatter
    }()
}

final class CounterTestViewController: UIHostingController<CounterTestView> {
    let model: CounterTestModel

    init(card: CounterCard, onSend: @escaping (CounterTestModel) -> Void) {
        let model = CounterTestModel(card: card)
        self.model = model
        super.init(rootView: CounterTestView(model: model, onSend: { onSend(model) }))
    }

    @available(*, unavailable)
    required dynamic init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

/// The counter's live bubble: its number and who sent it.
final class CounterBubbleViewController: UIViewController {
    let card: CounterCard
    private let onTap: () -> Void

    static let size = CGSize(width: 220, height: 110)

    init(card: CounterCard, onTap: @escaping () -> Void) {
        self.card = card
        self.onTap = onTap
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        let theme = Theme.current
        view.backgroundColor = theme.background

        let number = UILabel()
        number.text = "\(card.total)"
        number.font = Theme.font(.title)
        number.textColor = theme.ink
        let detail = UILabel()
        detail.text = "from \(card.sender), card \(card.id.prefix(3))"
        detail.font = Theme.font(.caption)
        detail.textColor = theme.inkMuted

        let stack = UIStackView(arrangedSubviews: [number, detail])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])
        view.isAccessibilityElement = true
        view.accessibilityTraits = .button
        view.accessibilityLabel = "Counter \(card.total)"
        view.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
    }

    @objc private func tapped() { onTap() }
}
#endif
