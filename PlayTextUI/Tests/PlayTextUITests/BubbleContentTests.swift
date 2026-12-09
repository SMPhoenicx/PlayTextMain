//
//  BubbleContentTests.swift
//  PlayTextUITests
//
//  What a live bubble shows for a message URL. Every visible bubble decodes
//  and replays an untrusted payload without a tap, so this gate must refuse
//  anything the expanded screen would refuse.
//

import Foundation
import PlayTextCore
import Testing
@testable import PlayTextUI

@Suite("BubbleContent")
@MainActor   // borrows BoardImageTests' histories, which are main-actor isolated
struct BubbleContentTests {

    /// The 225-move Gomoku draw, the worst-case payload (same construction as
    /// `GomokuEngineTests.drawGame`, which this target can't see).
    private static let gomokuDraw: [String] = {
        let all = 0..<225
        let p1 = all.filter { (($0 % 15 + 2 * ($0 / 15)) / 2) % 2 == 0 }
        let p2 = all.filter { (($0 % 15 + 2 * ($0 / 15)) / 2) % 2 == 1 }
        return (0..<225).map { String($0 % 2 == 0 ? p1[$0 / 2] : p2[$0 / 2]) }
    }()

    private func url(_ gameType: GameType, moves: [String]) throws -> URL {
        try #require(BoardImageTests.payload(gameType, moves).encodeToURL())
    }

    /// A payload URL carrying arbitrary bytes, for shapes `GamePayload` can't
    /// encode. Built like `GamePayload.makeURL`, so only the bytes are wrong.
    private func url(rawJSON: String) throws -> URL {
        let b64url = Data(rawJSON.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        var comps = try #require(URLComponents(url: GamePayload.baseURL, resolvingAgainstBaseURL: false))
        comps.queryItems = [URLQueryItem(name: "d", value: b64url)]
        return try #require(comps.url)
    }

    @Test("A legal history shows its board with the sender's caption", arguments: BoardImageTests.histories)
    func legalHistory(gameType: GameType, moves: [String]) throws {
        let payload = BoardImageTests.payload(gameType, moves)
        let snapshot = try #require(gameType.snapshot(payload: payload))
        let content = BubbleContent.make(url: try url(gameType, moves: moves))

        let caption = BubbleCaption.text(gameType: gameType, payload: payload, outcome: snapshot.outcome)
        #expect(content == .board(gameType, payload, caption: caption))
    }

    @Test("An invite shows the invite caption")
    func invite() throws {
        let payload = GameType.reversi.invitePayload(creatorToken: "bob", seed: 42, id: "AAAAAAAA")
        let content = BubbleContent.make(url: try #require(payload.encodeToURL()))

        #expect(content == .board(.reversi, payload, caption: "Reversi — tap to play! · 2 – 2"))
    }

    @Test("An open Sea Battle invite shows the invite caption")
    func seaBattleInvite() throws {
        let payload = GameType.seaBattle.invitePayload(creatorToken: "bob", seed: 42, id: "AAAAAAAA")
        let content = BubbleContent.make(url: try #require(payload.encodeToURL()))

        #expect(content == .board(.seaBattle, payload, caption: "Sea Battle — tap to play!"))
    }

    @Test("A Crazy 8 room that hasn't dealt loads as a board with its room caption")
    func crazy8Room() throws {
        let payload = GamePayload(g: "c8x", p: ["alice", "carol", "bob"], m: [], s: 42, su: ["r", nil, nil])
        let content = BubbleContent.make(url: try #require(payload.encodeToURL()))

        #expect(content == .board(.crazy8, payload, caption: "Crazy 8 — 1 of 3 ready"))
    }

    @Test("The worst-case Gomoku history still decodes")
    func worstCaseGomoku() throws {
        let content = BubbleContent.make(url: try url(.gomoku, moves: Self.gomokuDraw))

        guard case .board(let gameType, let payload, let caption) = content else {
            Issue.record("Expected a board, got \(content)")
            return
        }
        #expect(gameType == .gomoku)
        #expect(payload.m.count == 225)
        #expect(caption == "Gomoku — it's a draw!")
    }

    @Test("No URL can't be loaded")
    func noURL() {
        #expect(BubbleContent.make(url: nil) == .corrupt)
    }

    @Test("Undecodable URLs can't be loaded", arguments: [
        "https://example.com/g",
        "https://example.com/g?d=!!!",
    ])
    func undecodable(string: String) throws {
        #expect(BubbleContent.make(url: try #require(URL(string: string))) == .corrupt)
    }

    @Test("A payload that isn't JSON can't be loaded")
    func notJSON() throws {
        #expect(BubbleContent.make(url: try url(rawJSON: "not json")) == .corrupt)
    }

    @Test("A newer payload version needs an update")
    func newerVersion() throws {
        let content = BubbleContent.make(url: try url(rawJSON: #"{"v":3,"g":"ttt","p":[null,"bob"],"m":[]}"#))

        #expect(content == .unsupported)
    }

    @Test("An unknown game id needs an update")
    func unknownGame() throws {
        let payload = GamePayload(g: "zzz", p: [nil, "bob"], m: [])
        let content = BubbleContent.make(url: try #require(payload.encodeToURL()))

        #expect(content == .unsupported)
    }

    @Test("A tampered history can't be loaded", arguments: [
        (GameType.ticTacToe, ["0", "0"]),
        (.connectFour, ["7"]),
        (.reversi, ["0"]),
        (.mancala, ["x"]),
        (.chess, ["e2e5"]),
        (.checkers, ["9-13"]),
        (.darts, ["0,0,0"]),
        (.eightBall, ["0,500|||"]),  // the break needs a placement
        (.miniGolf, ["9000,500|99999,1"]),  // off the course
    ])
    func tampered(gameType: GameType, moves: [String]) throws {
        #expect(BubbleContent.make(url: try url(gameType, moves: moves)) == .corrupt)
    }

    @Test("The wrong seat count can't be loaded", arguments: [["bob"], ["a", "b", "c"]])
    func wrongSeats(seats: [String?]) throws {
        let payload = GamePayload(g: GameType.ticTacToe.rawValue, p: seats, m: [])
        let content = BubbleContent.make(url: try #require(payload.encodeToURL()))

        #expect(content == .corrupt)
    }
}
