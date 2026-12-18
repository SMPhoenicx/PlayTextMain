//
//  EightBallEngine.swift
//  PlayTextCore
//
//  Pure-logic 8-Ball (Phase 15 Part B). A move is one shot with its recorded
//  outcome, "INPUT|POT|FC|POS":
//  - INPUT: "a,p", or "a,p,x,y" with ball in hand: the angle in hundredths of
//    a degree, the power, and where the cue was placed; then "/f,s" when the
//    shot has spin (Part C3): follow and side, each −100...100, never "0,0"
//  - POT: the ids that dropped, ascending (0 is the cue)
//  - FC: the first ball the cue touched, or empty
//  - POS: "id:x,y" for every ball left, ascending, joined by ";"
//  - FACES (Phase 15.75 Part D), only when present: "id:x,y,z,w" for balls
//    on the table as the shot began, ascending, joined by ";": each ball's
//    orientation in the table's frame, its unit quaternion in hundredths
//    with w ≥ 0. Presentation only, so the turn's replay starts from the
//    faces its shooter saw; replay checks its form, never its meaning.
//
//  The shooter's device simulates the shot and reports the outcome; replay
//  never simulates. The rules follow from POT and FC alone. Positions are
//  only checked for plausibility (the right balls, on the table, not
//  overlapping), so the physics may be retuned without breaking games.
//
//  History is stripped by place (`stripped`): each move keeps only what a
//  receiver needs, and each place has one spelling.
//

import Foundation

public struct EightBallEngine: GameEngine, Equatable {
    public enum Group: Equatable, Sendable {
        case solids, stripes

        public func contains(_ id: Int) -> Bool {
            switch self {
            case .solids:  (1...7).contains(id)
            case .stripes: (9...15).contains(id)
            }
        }
    }

    public enum Foul: Equatable, Sendable {
        case scratch, noContact, wrongBallFirst
    }

    /// Where the tip struck the cue ball, in hundredths of the most there
    /// is: `follow` above center (+) or below (−, draw), `side` right (+)
    /// or left (−). Legal inside the ball's face: `follow² + side² ≤ 100²`.
    public struct ShotSpin: Equatable, Sendable {
        public var follow: Int
        public var side: Int

        public static let zero = ShotSpin(follow: 0, side: 0)

        public init(follow: Int, side: Int) {
            self.follow = follow
            self.side = side
        }

        public var isOnBall: Bool {
            let most = EightBallEngine.maxSpin
            // The range first: squaring a received huge number would trap.
            return (-most...most).contains(follow) && (-most...most).contains(side)
                && follow * follow + side * side <= most * most
        }
    }

    /// What the shooter did: aim, power, spin and, with ball in hand, where the cue went.
    public struct Input: Equatable, Sendable {
        /// Hundredths of a degree, counterclockwise from +x.
        public var angle: Int
        public var power: Int
        public var placement: PoolPoint?
        public var spin: ShotSpin

        public init(angle: Int, power: Int, placement: PoolPoint?, spin: ShotSpin = .zero) {
            self.angle = angle
            self.power = power
            self.placement = placement
            self.spin = spin
        }
    }

    /// A ball's orientation as the shot began, in the table's frame (x
    /// along the table, y across it, z up): its unit quaternion in
    /// hundredths, w ≥ 0 (q and −q are one rotation). All four parts travel:
    /// rebuilding w from the others magnifies rounding where w is small.
    /// Presentation only: the scene turns it into the ball's faces.
    public struct Face: Equatable, Sendable {
        public var id: Int
        public var x: Int
        public var y: Int
        public var z: Int
        public var w: Int

        public init(id: Int, x: Int, y: Int, z: Int, w: Int) {
            self.id = id
            self.x = x
            self.y = y
            self.z = z
            self.w = w
        }

        /// A unit quaternion rounded to hundredths: each part −100…100, w ≥ 0,
        /// and its squares summing to within `faceTolerance` of 100².
        public var isUnit: Bool {
            let most = EightBallEngine.maxFace
            // The range first: squaring a received huge number would trap.
            guard [x, y, z].allSatisfy({ (-most...most).contains($0) }), (0...most).contains(w) else { return false }
            return abs(x * x + y * y + z * z + w * w - most * most) <= EightBallEngine.faceTolerance
        }
    }

    /// One shot. Fields a place in the history doesn't keep are nil.
    public struct Move: Equatable, Sendable {
        public var input: Input?
        public var potted: [Int]
        public var firstContact: Int?
        /// nil when stripped, and when no ball is left (both spell "").
        public var positions: [PoolBall]?
        /// The faces as the shot began, by ascending id; nil when stripped
        /// or never recorded (an older app). Never empty.
        public var faces: [Face]?

        public init(input: Input?, potted: [Int], firstContact: Int?, positions: [PoolBall]?, faces: [Face]? = nil) {
            self.input = input
            self.potted = potted
            self.firstContact = firstContact
            self.positions = positions
            self.faces = faces
        }
    }

    /// A shot of the newest turn, for the receiver's replay animation.
    public struct PlayedShot: Equatable, Sendable {
        public let player: Int
        public let input: Input
        public let potted: [Int]
        public let firstContact: Int?
        public let foul: Foul?
        /// The game's first shot: an 8 that drops on it goes back to the rack's center.
        public let isBreak: Bool
    }

    /// Ends the game when nobody has won by then, and bounds the worst-case
    /// payload (the size test).
    public static let maxShots = 150
    public static let maxAngle = 35999
    public static let maxPower = 1000
    /// A spin component at the cue ball's edge (`ShotSpin`).
    public static let maxSpin = 100
    /// A face component for a whole unit (`Face`).
    public static let maxFace = 100
    /// How far a rounded face's squares may sum from `maxFace`²: rounding
    /// four parts of a unit by half a hundredth each moves it by at most
    /// Σ|part| + 1 ≤ 201.
    public static let faceTolerance = 201
    /// Resting balls may overlap by this much: each coordinate is rounded at rest.
    public static let overlapTolerance = 2
    /// Nearest-placement search step, in table units.
    static let placementSearchStep = 5

    public private(set) var outcome: GameOutcome = .inProgress
    /// Whose turn it is, as stored state; `apply` hands the turn over.
    private(set) var playerToMove = 1
    public private(set) var shotCount = 0
    /// The player who has solids; nil while the table is open.
    private var solidsPlayer: Int?
    /// The shooter may place the cue: on the break, and after a foul.
    public private(set) var ballInHand = true
    /// By id; the cue is off until the break places it.
    private var onTable = [false] + [Bool](repeating: true, count: 15)
    /// The newest resting positions. Unknown (nil) only partway through
    /// replaying a stripped history: the newest move always carries them.
    private var positions: [PoolBall]? = PoolTable.rack.sorted { $0.id < $1.id }
    /// Where the newest move's turn began.
    private var turnStart: [PoolBall]? = PoolTable.rack.sorted { $0.id < $1.id }
    /// The faces the newest turn's first shot recorded, if it did.
    private var turnFaces: [Face]?
    /// Who played the newest move.
    private var lastShooter: Int?
    /// The newest move's turn, shot by shot.
    public private(set) var newestTurn: [PlayedShot] = []

    public init() {}

    public var currentPlayerNumber: Int? {
        outcome == .inProgress ? playerToMove : nil
    }

    public var isBreak: Bool { shotCount == 0 }

    public func isOnTable(_ id: Int) -> Bool {
        onTable.indices.contains(id) && onTable[id]
    }

    public func group(of player: Int) -> Group? {
        solidsPlayer.map { $0 == player ? .solids : .stripes }
    }

    /// Balls of `group` no longer on the table.
    public func pottedCount(of group: Group) -> Int {
        (1...15).filter { group.contains($0) && !onTable[$0] }.count
    }

    /// The balls the shooter may hit first.
    public var legalTargets: [Int] { targets(for: playerToMove) }

    /// Every ball on the table, by id. A replayed engine always knows them.
    public var latestPositions: [PoolBall] { positions ?? [] }

    /// Where the newest move's turn started: the receiver replays that turn's
    /// shots from here (`newestTurn`), then snaps to `latestPositions`.
    public var turnStartPositions: [PoolBall] { turnStart ?? [] }

    /// The faces the newest turn began with, as its first shot recorded
    /// them: the receiver turns `turnStartPositions`' balls to these before
    /// replaying. nil when that shot carries none (an older app).
    public var turnStartFaces: [Face]? { turnFaces }

    // MARK: - Codec

    public static func decodeMove(_ s: String) -> Move? {
        let fields = s.split(separator: "|", omittingEmptySubsequences: false)
        // FACES is written only when present, so a fifth field is never empty.
        guard fields.count == 4 || (fields.count == 5 && !fields[4].isEmpty) else { return nil }
        var move = Move(input: nil, potted: [], firstContact: nil, positions: nil)

        if !fields[0].isEmpty {
            let parts = fields[0].split(separator: "/", omittingEmptySubsequences: false)
            guard parts.count <= 2 else { return nil }
            let numbers = parts[0].split(separator: ",", omittingEmptySubsequences: false).map { decodeNumber($0) }
            guard numbers.count == 2 || numbers.count == 4,
                  let values = allPresent(numbers), values.allSatisfy({ $0 >= 0 }) else { return nil }
            var spin = ShotSpin.zero
            if parts.count == 2 {
                // No spin is never written, so each input has one spelling.
                guard let pair = allPresent(parts[1].split(separator: ",", omittingEmptySubsequences: false)
                        .map({ decodeNumber($0) })),
                      pair.count == 2, pair != [0, 0] else { return nil }
                spin = ShotSpin(follow: pair[0], side: pair[1])
            }
            move.input = Input(angle: values[0], power: values[1],
                               placement: values.count == 4 ? PoolPoint(x: values[2], y: values[3]) : nil,
                               spin: spin)
        }
        if !fields[1].isEmpty {
            guard let ids = allPresent(fields[1].split(separator: ",", omittingEmptySubsequences: false)
                    .map({ decodeNumber($0) })),
                  ids.allSatisfy({ $0 >= 0 }), isStrictlyAscending(ids) else { return nil }
            move.potted = ids
        }
        if !fields[2].isEmpty {
            guard let id = decodeNumber(fields[2]), id >= 0 else { return nil }
            move.firstContact = id
        }
        if !fields[3].isEmpty {
            var balls: [PoolBall] = []
            for entry in fields[3].split(separator: ";", omittingEmptySubsequences: false) {
                let idAndPoint = entry.split(separator: ":", omittingEmptySubsequences: false)
                guard idAndPoint.count == 2, let id = decodeNumber(idAndPoint[0]), id >= 0 else { return nil }
                let xy = idAndPoint[1].split(separator: ",", omittingEmptySubsequences: false)
                guard xy.count == 2, let x = decodeNumber(xy[0]), let y = decodeNumber(xy[1]) else { return nil }
                balls.append(PoolBall(id: id, x: x, y: y))
            }
            guard isStrictlyAscending(balls.map(\.id)) else { return nil }
            move.positions = balls
        }
        if fields.count == 5 {
            var faces: [Face] = []
            for entry in fields[4].split(separator: ";", omittingEmptySubsequences: false) {
                let idAndFace = entry.split(separator: ":", omittingEmptySubsequences: false)
                guard idAndFace.count == 2, let id = decodeNumber(idAndFace[0]), id >= 0,
                      let parts = allPresent(idAndFace[1].split(separator: ",", omittingEmptySubsequences: false)
                        .map({ decodeNumber($0) })), parts.count == 4 else { return nil }
                faces.append(Face(id: id, x: parts[0], y: parts[1], z: parts[2], w: parts[3]))
            }
            guard isStrictlyAscending(faces.map(\.id)) else { return nil }
            move.faces = faces
        }
        return move
    }

    public static func encodeMove(_ m: Move) -> String {
        let input = m.input.map { input in
            ([input.angle, input.power] + (input.placement.map { [$0.x, $0.y] } ?? []))
                .map(String.init).joined(separator: ",")
                + (input.spin == .zero ? "" : "/\(input.spin.follow),\(input.spin.side)")
        } ?? ""
        let potted = m.potted.map(String.init).joined(separator: ",")
        let firstContact = m.firstContact.map(String.init) ?? ""
        let positions = (m.positions ?? []).map { "\($0.id):\($0.x),\($0.y)" }.joined(separator: ";")
        let faces = (m.faces ?? []).map { "\($0.id):\($0.x),\($0.y),\($0.z),\($0.w)" }.joined(separator: ";")
        return ([input, potted, firstContact, positions] + (faces.isEmpty ? [] : [faces])).joined(separator: "|")
    }

    /// A canonical decimal: an optional minus sign, no "+", "-0", leading
    /// zeros or spaces, so every number has one spelling.
    private static func decodeNumber(_ s: Substring) -> Int? {
        guard let n = Int(s), String(n) == s else { return nil }
        return n
    }

    private static func isStrictlyAscending(_ ids: [Int]) -> Bool {
        zip(ids, ids.dropFirst()).allSatisfy { $0 < $1 }
    }

    // MARK: - Plausibility

    /// Checks every field the move carries; stripped fields are the
    /// history's business (`replay`). Positions are judged plausible, never
    /// re-simulated: the shooter's device is trusted (PAYLOAD_POLICY rule 7).
    public func isLegal(_ move: Move) -> Bool {
        guard outcome == .inProgress else { return false }
        if let input = move.input {
            guard (0...Self.maxAngle).contains(input.angle), (1...Self.maxPower).contains(input.power),
                  input.spin.isOnBall, (input.placement != nil) == ballInHand else { return false }
            // Unknown positions mean an older move, which may not carry an
            // input at all; `replay` rejects it there.
            if let placement = input.placement, positions != nil, !isLegalPlacement(placement) { return false }
        }
        if let faces = move.faces {
            // Only a shot carries faces: each of a ball on the table as it
            // began (the cue too once placed), one spelling each.
            guard let input = move.input, !faces.isEmpty, Self.isStrictlyAscending(faces.map(\.id)),
                  faces.allSatisfy({ face in
                      face.isUnit && (onTable.indices.contains(face.id) && onTable[face.id]
                                          || face.id == 0 && input.placement != nil)
                  }) else { return false }
        }
        // The cue is always on the table when a shot starts.
        guard move.potted.allSatisfy({ $0 == 0 || isObjectBallOnTable($0) }) else { return false }
        if let id = move.firstContact, !isObjectBallOnTable(id) { return false }
        if let balls = move.positions {
            guard balls.map(\.id) == idsLeft(after: move),
                  balls.allSatisfy({ PoolTable.isRestInBounds($0.point) }),
                  !Self.anyOverlap(balls) else { return false }
            if respotsEight(move) {
                let others = balls.filter { $0.id != 8 }
                guard balls.first(where: { $0.id == 8 })?.point == Self.respotPoint(around: others) else { return false }
            }
        }
        return true
    }

    /// A spot the cue may be placed on now: wholly inside the cushions,
    /// touching no other ball (touching is fine), and on the break behind
    /// the head string.
    public func isLegalPlacement(_ p: PoolPoint) -> Bool {
        guard PoolTable.isPlacementInBounds(p), !isBreak || p.x <= PoolTable.headStringX else { return false }
        let diameter = 2 * PoolTable.ballRadius
        return latestPositions.allSatisfy { ball in
            ball.id == 0 || Self.distanceSquared(ball.point, p) >= diameter * diameter
        }
    }

    /// The legal placement nearest `target`, no farther than `radius` from
    /// it, or nil. Searches outward on a fine integer grid, so a drag onto a
    /// ball or into a cushion snaps beside it instead of being refused.
    public func nearestLegalPlacement(to target: PoolPoint, within radius: Int) -> PoolPoint? {
        Self.nearest(to: target, within: radius, where: isLegalPlacement)
    }

    /// The point nearest `target` that `isFree`, no farther than `radius`,
    /// or nil: `target` itself, else rings of `placementSearchStep` outward.
    /// Among equally near points the first found wins, so both devices agree.
    private static func nearest(to target: PoolPoint, within radius: Int,
                                where isFree: (PoolPoint) -> Bool) -> PoolPoint? {
        if isFree(target) { return target }
        let step = placementSearchStep
        let maxRing = radius / step
        var best: PoolPoint?
        var bestDistance2 = radius * radius + 1
        var ring = 1
        // A point on ring k is at least k steps away, so once a found point
        // is closer than the next ring, nothing farther out can beat it.
        while ring <= maxRing, ring * step * ring * step < bestDistance2 {
            for i in -ring...ring {
                for j in -ring...ring where max(abs(i), abs(j)) == ring {
                    let p = PoolPoint(x: target.x + i * step, y: target.y + j * step)
                    let d2 = distanceSquared(p, target)
                    if d2 < bestDistance2, isFree(p) {
                        best = p
                        bestDistance2 = d2
                    }
                }
            }
            ring += 1
        }
        return best
    }

    /// Where an 8 that dropped on the break goes: the rack's center, or if a
    /// resting ball covers it, the nearest free point on the line behind it
    /// toward the foot cushion (then, if the whole line is covered, toward
    /// the head; then, with the whole line covered, the free point nearest
    /// the rack's center). Integer math, so both devices agree.
    public static func respotPoint(around others: [PoolBall]) -> PoolPoint {
        let center = PoolTable.rackCenter
        let diameter = 2 * PoolTable.ballRadius
        func isFree(_ p: PoolPoint) -> Bool {
            others.allSatisfy { distanceSquared($0.point, p) >= diameter * diameter }
        }
        func isFree(_ x: Int) -> Bool { isFree(PoolPoint(x: x, y: center.y)) }
        let farthest = PoolTable.width - PoolTable.ballRadius
        if let x = (center.x...farthest).first(where: isFree) { return PoolPoint(x: x, y: center.y) }
        if let x = (PoolTable.ballRadius..<center.x).reversed().first(where: isFree) {
            return PoolPoint(x: x, y: center.y)
        }
        // At this ball size, 13 balls can cover the whole line. Fifteen can't
        // cover the table, so the search always finds a point.
        return nearest(to: center, within: PoolTable.width, where: { PoolTable.isPlacementInBounds($0) && isFree($0) })
            ?? center
    }

    private func isObjectBallOnTable(_ id: Int) -> Bool {
        (1...15).contains(id) && onTable[id]
    }

    private func respotsEight(_ move: Move) -> Bool {
        isBreak && move.potted.contains(8)
    }

    /// The ids that must rest after `move`: the cue unless it dropped, and
    /// every object ball still up (an 8 that dropped on the break comes back).
    private func idsLeft(after move: Move) -> [Int] {
        (0...15).filter { id in
            if id == 0 { return !move.potted.contains(0) }
            if id == 8, respotsEight(move) { return true }
            return onTable[id] && !move.potted.contains(id)
        }
    }

    private static func anyOverlap(_ balls: [PoolBall]) -> Bool {
        let closest = 2 * PoolTable.ballRadius - overlapTolerance
        for (i, a) in balls.enumerated() {
            for b in balls[(i + 1)...] where distanceSquared(a.point, b.point) < closest * closest {
                return true
            }
        }
        return false
    }

    private static func distanceSquared(_ a: PoolPoint, _ b: PoolPoint) -> Int {
        (a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)
    }

    // MARK: - Rules

    /// The shooter's group still up (on an open table, every object ball
    /// but the 8), or the 8 once there are none.
    private func targets(for player: Int) -> [Int] {
        let group = group(of: player)
        let ids = (1...15).filter { $0 != 8 && onTable[$0] && (group?.contains($0) ?? true) }
        return ids.isEmpty ? [8] : ids
    }

    public mutating func apply(_ move: Move) {
        let player = playerToMove
        let opponent = player == 1 ? 2 : 1
        let wasBreak = isBreak
        let targets = targets(for: player)
        let scratch = move.potted.contains(0)
        let objects = move.potted.filter { $0 != 0 }
        let foul: Foul? = if scratch {
            .scratch
        } else if let contact = move.firstContact {
            targets.contains(contact) ? nil : .wrongBallFirst
        } else {
            .noContact
        }

        if lastShooter != player {
            turnStart = positions
            turnFaces = move.faces
            newestTurn = []
            lastShooter = player
        }
        if let input = move.input {
            newestTurn.append(PlayedShot(player: player, input: input, potted: move.potted,
                                         firstContact: move.firstContact, foul: foul, isBreak: wasBreak))
        }
        let left = idsLeft(after: move)
        positions = left.isEmpty ? [] : move.positions
        onTable = (0...15).map(left.contains)
        shotCount += 1

        if objects.contains(8), !wasBreak {
            outcome = foul == nil && targets == [8] ? .won(by: player) : .won(by: opponent)
            return
        }
        var keepsTurn = false
        if foul == nil, !(wasBreak && objects.contains(8)) {
            if solidsPlayer == nil, !wasBreak {
                let solids = objects.contains { Group.solids.contains($0) }
                let stripes = objects.contains { Group.stripes.contains($0) }
                if solids != stripes { solidsPlayer = solids ? player : opponent }
            }
            let group = group(of: player)
            keepsTurn = objects.contains { group?.contains($0) ?? true }
        }
        ballInHand = foul != nil
        if !keepsTurn { playerToMove = opponent }
        if shotCount == Self.maxShots { outcome = capOutcome() }
    }

    /// Fewer of their group left wins; equal counts, or an open table, draw.
    private func capOutcome() -> GameOutcome {
        guard let solidsPlayer else { return .draw }
        let solidsLeft = 7 - pottedCount(of: .solids), stripesLeft = 7 - pottedCount(of: .stripes)
        guard solidsLeft != stripesLeft else { return .draw }
        let stripesPlayer = solidsPlayer == 1 ? 2 : 1
        return .won(by: solidsLeft < stripesLeft ? solidsPlayer : stripesPlayer)
    }

    // MARK: - Replay and stripping

    /// The engine after `moves`, each move's shooter, and whether each left
    /// the table empty. nil on the first illegal move.
    private static func run(_ moves: [Move]) -> (engine: EightBallEngine, shooters: [Int], emptied: [Bool])? {
        var engine = EightBallEngine()
        var shooters: [Int] = [], emptied: [Bool] = []
        for move in moves {
            guard engine.isLegal(move) else { return nil }
            shooters.append(engine.playerToMove)
            engine.apply(move)
            emptied.append(engine.positions == [])
        }
        return (engine, shooters, emptied)
    }

    /// `moves` cut to the fields each place keeps:
    /// - the newest move: everything but FACES, unless it starts its turn
    /// - the newest turn's first move: FACES too, when it has them
    /// - the newest turn's other moves: INPUT, POT and FC
    /// - the previous turn's last move: POT, FC and POS
    /// - every older move: POT and FC
    /// nil if the history doesn't replay or lacks a field its place keeps.
    /// The send path applies it to the history plus the new, full move.
    public static func stripped(_ moves: [String]) -> [String]? {
        guard let decoded = allPresent(moves.map(decodeMove)), let run = run(decoded) else { return nil }
        return strippedForms(decoded, shooters: run.shooters, emptied: run.emptied)?.map(encodeMove)
    }

    /// Replays a stripped history: every move legal, and each in exactly its
    /// place's form, so each place has one spelling.
    public static func replay(_ moves: [String], setup: Void) -> EightBallEngine? {
        guard let decoded = allPresent(moves.map(decodeMove)), let run = run(decoded),
              let forms = strippedForms(decoded, shooters: run.shooters, emptied: run.emptied),
              forms.map(encodeMove) == moves else { return nil }
        return run.engine
    }

    private static func strippedForms(_ moves: [Move], shooters: [Int], emptied: [Bool]) -> [Move]? {
        guard let newest = moves.indices.last else { return [] }
        // Turns alternate, so a turn is a run of one shooter's moves.
        var turnStart = newest
        while turnStart > 0, shooters[turnStart - 1] == shooters[newest] { turnStart -= 1 }

        var forms: [Move] = []
        for (index, move) in moves.enumerated() {
            let keepsInput = index >= turnStart
            let keepsPositions = index == newest || index == turnStart - 1
            if keepsInput, move.input == nil { return nil }
            if keepsPositions, move.positions == nil, !emptied[index] { return nil }
            forms.append(Move(input: keepsInput ? move.input : nil, potted: move.potted,
                              firstContact: move.firstContact, positions: keepsPositions ? move.positions : nil,
                              faces: index == turnStart ? move.faces : nil))
        }
        return forms
    }

    // MARK: - Simulating a shot

    /// The cue's launch speed for a power: linear up to `maxBallSpeed`.
    public static func speed(power: Int, tuning: PhysicsTuning) -> Double {
        Double(power) / Double(maxPower) * tuning.maxBallSpeed
    }

    /// The shot from `positions`, with the cue moved to the placement if
    /// there is one: the shooter's device runs it to rest, and a receiver
    /// steps a copy for each shot of the newest turn.
    ///
    /// nil when there's no cue to strike: neither in `positions` nor placed.
    /// A receiver rebuilds each later shot's start by simulating the one
    /// before, and its physics may differ from the sender's (another app
    /// version's tuning), so its cue may have dropped where the sender's
    /// didn't. The scene then snaps to `latestPositions` instead of crashing.
    public static func simulation(input: Input, from positions: [PoolBall],
                                  tuning: PhysicsTuning = PoolTable.tuning) -> Simulation? {
        var balls = positions.filter { $0.id != 0 || input.placement == nil }
        if let placement = input.placement {
            balls.append(PoolBall(id: 0, x: placement.x, y: placement.y))
        }
        guard balls.contains(where: { $0.id == 0 }) else { return nil }
        return Simulation(
            world: PoolTable.world,
            balls: balls.map { BallPosition(id: $0.id, position: Vec2(Double($0.x), Double($0.y))) },
            shot: Shot(ball: 0, direction: Direction(angle: input.angle), speed: speed(power: input.power, tuning: tuning),
                       spin: Spin(follow: Double(input.spin.follow) / Double(maxSpin),
                                  side: Double(input.spin.side) / Double(maxSpin))),
            tuning: tuning)
    }

    /// Where the balls rest after a shot: rounded to the integer grid, and
    /// on the break an 8 that dropped is respotted. The next shot starts
    /// from these, on every device.
    public static func positions(after result: SimResult, isBreak: Bool) -> [PoolBall] {
        var balls = roundedAtRest(result.finalPositions).map {
            PoolBall(id: $0.id, x: Int($0.position.x), y: Int($0.position.y))
        }
        if isBreak, result.captured.contains(where: { $0.ball == 8 }) {
            let spot = respotPoint(around: balls)
            balls.append(PoolBall(id: 8, x: spot.x, y: spot.y))
            balls.sort { $0.id < $1.id }
        }
        return balls
    }

    /// Simulates `input` from the newest positions and records it as the
    /// full move the shooter sends. nil without a cue to strike, which a
    /// legal input never lacks: ball in hand places it.
    public func move(for input: Input, tuning: PhysicsTuning = PoolTable.tuning) -> (move: Move, result: SimResult)? {
        guard var simulation = Self.simulation(input: input, from: latestPositions, tuning: tuning) else { return nil }
        while !simulation.isAtRest {
            simulation.step()
        }
        let result = simulation.result
        let balls = Self.positions(after: result, isBreak: isBreak)
        let move = Move(input: input, potted: result.captured.map(\.ball).sorted(),
                        firstContact: result.firstContact, positions: balls.isEmpty ? nil : balls)
        return (move, result)
    }
}

/// The unwrapped elements, or nil if any is nil.
private func allPresent<T>(_ elements: [T?]) -> [T]? {
    var out: [T] = []
    for element in elements {
        guard let element else { return nil }
        out.append(element)
    }
    return out
}
