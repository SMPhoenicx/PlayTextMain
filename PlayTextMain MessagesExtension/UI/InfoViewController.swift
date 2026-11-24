//
//  InfoViewController.swift
//  PlayTextMain MessagesExtension
//
//  A secondary screen (UIUX §4): a title top-left and the message on a
//  `surface` card. Used for "waiting to send", "can't be loaded" and "needs a
//  newer version". None of them has an action, so there's no button.
//

import UIKit
import PlayTextUI

final class InfoViewController: UIViewController {

    /// Shared with the live bubble's error card, so the two can't drift.
    static let corruptMessage = "This game can't be loaded."
    static let unsupportedMessage = "This game needs a newer version of the app."

    private let titleText: String
    private let message: String

    init(title: String, message: String) {
        self.titleText = title
        self.message = message
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        let theme = Theme.current
        view.backgroundColor = theme.background
        FeltView.install(in: view)

        let titleLabel = UILabel()
        titleLabel.text = titleText
        titleLabel.font = Theme.font(.title)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.textColor = theme.ink
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.7
        titleLabel.accessibilityTraits = .header

        let messageLabel = UILabel()
        messageLabel.text = message
        messageLabel.font = Theme.font(.body)
        messageLabel.adjustsFontForContentSizeCategory = true
        messageLabel.textColor = theme.ink
        messageLabel.numberOfLines = 0

        let card = CardView()
        messageLabel.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(messageLabel)

        let stack = UIStackView(arrangedSubviews: [titleLabel, card])
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)

        let margin = theme.metrics.margin
        NSLayoutConstraint.activate([
            messageLabel.topAnchor.constraint(equalTo: card.topAnchor, constant: margin),
            messageLabel.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -margin),
            messageLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: margin),
            messageLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -margin),

            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: margin),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -margin)
        ])
    }
}
