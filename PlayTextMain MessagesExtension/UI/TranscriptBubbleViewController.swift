//
//  TranscriptBubbleViewController.swift
//  PlayTextMain MessagesExtension
//
//  A live bubble (Phase 4.5 Part F): the board drawn with the viewer's own
//  traits, plus the caption bar that live layouts don't draw themselves. One
//  instance runs per visible bubble, so it stays light: one Core Graphics image
//  (`PieceArt.draw` through `BoardImage`), no scene, no textures, no move flow.
//

import UIKit
import os
import PlayTextCore
import PlayTextUI

final class TranscriptBubbleViewController: UIViewController {

    let content: BubbleContent
    private let onTap: () -> Void

    private let imageView = UIImageView()
    private let captionLabel = UILabel()
    /// The error card's text, measured directly for the bubble's height.
    private let cardLabel = UILabel()
    /// The traits the current image was drawn with, so a layout pass or a
    /// trait change that keeps them doesn't redraw.
    private var renderedFor: (style: UIUserInterfaceStyle, scale: CGFloat)?

    private static let maxWidth = BoardImage.maxSize
    private static let captionPadding: CGFloat = 10
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "PlayText",
                                    category: "transcript")

    /// `onTap` opens the game: a tap may land in this instance instead of
    /// reaching `didSelect`.
    init(content: BubbleContent, onTap: @escaping () -> Void) {
        self.content = content
        self.onTap = onTap
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.current.background
        view.isAccessibilityElement = true
        view.accessibilityTraits = .button
        switch content {
        case .board(_, _, let caption):
            buildBoard(caption: caption)
        case .corrupt:
            buildCard(message: InfoViewController.corruptMessage)
        case .unsupported:
            buildCard(message: InfoViewController.unsupportedMessage)
        }
        view.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        // The user toggling light/dark with the thread open.
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitDisplayScale.self]) {
            (bubble: TranscriptBubbleViewController, _: UITraitCollection) in
            bubble.renderBoardIfNeeded()
        }
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        // The first pass with the parent's real traits; an unattached view has none.
        renderBoardIfNeeded()
    }

    /// The bubble's size for `MessagesViewController.contentSizeThatFits`:
    /// at most 300 pt wide, the board at its own aspect plus the caption bar.
    func contentSize(fitting size: CGSize) -> CGSize {
        loadViewIfNeeded()
        let width = min(Self.maxWidth, size.width)
        switch content {
        case .board:
            renderBoardIfNeeded()
            let aspect = imageView.image.map { $0.size.height / max($0.size.width, 1) } ?? 1
            let bar = captionLabel.font.lineHeight.rounded(.up) + 2 * Self.captionPadding
            return CGSize(width: width, height: (width * aspect).rounded(.up) + bar)
        case .corrupt, .unsupported:
            // Measure the text, not `view`: `setChild` pins it to the
            // parent, whose current height would leak into a fitted size.
            let margin = Theme.current.metrics.margin
            let text = cardLabel.sizeThatFits(CGSize(width: width - 2 * margin,
                                                     height: .greatestFiniteMagnitude))
            return CGSize(width: width, height: text.height.rounded(.up) + 2 * margin)
        }
    }

    // MARK: - Content

    private func buildBoard(caption: String) {
        let theme = Theme.current
        imageView.contentMode = .scaleAspectFit
        view.accessibilityLabel = caption

        captionLabel.text = caption
        captionLabel.font = Theme.font(.pill)
        captionLabel.adjustsFontForContentSizeCategory = true
        // The bar sits in the chat, not on the felt, so it follows the chat's
        // mode: the one element that does (Phase 8.5 decision 4).
        captionLabel.textColor = theme.captionInk
        captionLabel.adjustsFontSizeToFitWidth = true
        captionLabel.minimumScaleFactor = 0.7

        let bar = UIView()
        bar.backgroundColor = theme.captionBar
        for subview in [imageView, bar, captionLabel] {
            subview.translatesAutoresizingMaskIntoConstraints = false
        }
        bar.addSubview(captionLabel)
        view.addSubview(imageView)
        view.addSubview(bar)

        let margin = theme.metrics.margin
        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: view.topAnchor),
            imageView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            imageView.bottomAnchor.constraint(equalTo: bar.topAnchor),

            bar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            captionLabel.topAnchor.constraint(equalTo: bar.topAnchor, constant: Self.captionPadding),
            captionLabel.bottomAnchor.constraint(equalTo: bar.bottomAnchor, constant: -Self.captionPadding),
            captionLabel.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: margin),
            captionLabel.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -margin)
        ])
    }

    private func buildCard(message: String) {
        let theme = Theme.current
        view.accessibilityLabel = message

        let label = cardLabel
        label.text = message
        label.font = Theme.font(.body)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = theme.ink
        label.numberOfLines = 0

        let card = CardView()
        label.translatesAutoresizingMaskIntoConstraints = false
        card.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(label)
        view.addSubview(card)

        let margin = theme.metrics.margin
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: card.topAnchor, constant: margin),
            label.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -margin),
            label.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: margin),
            label.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -margin),

            card.topAnchor.constraint(equalTo: view.topAnchor),
            card.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            card.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            card.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
    }

    /// Draws the board with this view's traits, unless it's already drawn
    /// with them. The render time is the on-device check of the < 50 ms target.
    private func renderBoardIfNeeded() {
        guard case .board(let gameType, let payload, _) = content else { return }
        let traits = view.traitCollection
        if let renderedFor, renderedFor.style == traits.userInterfaceStyle,
           renderedFor.scale == traits.displayScale {
            return
        }
        var image: UIImage?
        let elapsed = ContinuousClock().measure {
            image = BoardImage.make(gameType: gameType, payload: payload, size: Self.maxWidth,
                                    traits: traits)
        }
        imageView.image = image
        renderedFor = (traits.userInterfaceStyle, traits.displayScale)
        let dark = traits.userInterfaceStyle == .dark
        Self.log.notice("Rendered \(gameType.rawValue, privacy: .public) with \(payload.m.count) moves, dark \(dark), in \(elapsed / .milliseconds(1), format: .fixed(precision: 1)) ms")
    }

    @objc private func tapped() {
        Self.log.notice("Bubble tapped")
        onTap()
    }
}
