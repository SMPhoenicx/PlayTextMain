//
//  PhysicsTuning.swift
//  PlayTextCore
//
//  Every simulator knob, in one place, to tune from phone feel (Phase 15).
//  None of this is wire data: moves carry recorded outcomes and replay never
//  simulates, so these may change after 1.0 without breaking games in flight.
//
//  Units: world units, seconds, and per-tick factors at Simulation.tick. The
//  defaults were sized for a ball radius of 225; each game keeps a preset
//  beside its world (`PoolTable.tuning`, radius 380).
//

import Foundation

public struct PhysicsTuning: Sendable, Equatable {
    // MARK: Motion

    /// Velocity is multiplied by this every tick (0.9965 per tick keeps
    /// about 43% of the speed after a second).
    public var friction = 0.9965
    /// A constant rolling deceleration (units/s²), after `friction`. The
    /// factor alone starts fast and crawls for a long time; this is how a
    /// rolling ball really stops, so a low factor still ends crisply. It
    /// never turns a ball around.
    public var rollingDecel = 0.0
    /// Below this speed (units/s) a ball stops, unless a slope or the cup's
    /// pull is acting on it (see `stallDistance`). Contacts slower than this
    /// make no event.
    public var restSpeed = 40.0
    /// Under a slope or the cup's pull, a ball stops once it has stayed
    /// within `stallDistance` (units) of one spot for `stallTime` (seconds):
    /// settled in a valley or pinned against a wall. A ball turning at its
    /// apex on a slope moves farther than that, so it rolls back.
    public var stallDistance = 10.0
    public var stallTime = 0.25
    /// Shots and kicks are clamped to this (units/s). It must keep a ball's
    /// step per tick under its radius (167 < 225, the smallest so far), or it could tunnel
    /// through a wall; a test pins that.
    public var maxBallSpeed = 40_000.0

    // MARK: Bounces

    /// Ball on ball, equal masses. 1 would be perfectly elastic.
    public var ballRestitution = 0.95
    /// Ball on a wall, a cushion or an obstacle: the normal speed kept.
    public var wallRestitution = 0.8
    /// Every wall bounce loses at least this fraction of the ball's speed, so
    /// a grazing bounce can't keep a ball ping-ponging forever.
    public var minBounceLoss = 0.05

    // MARK: Spin (8-Ball, Phase 15 Part C3; all 0 elsewhere, so spin does nothing)

    /// Follow or draw becomes this share of its spin (`Spin.follow` × the
    /// launch speed) as extra velocity along the cue's line, released at
    /// its first contact with a ball: forward with follow, back with draw.
    /// A cushion before that wears it off.
    public var spinGain = 0.0
    /// Spin is multiplied by this every tick until it's used (like
    /// `friction`), so a long shot keeps less of it.
    public var spinDecay = 1.0
    /// Released follow or draw turns into velocity at this rate (units/s²),
    /// so the cue's path curves after a contact instead of jumping. 0
    /// releases it at once.
    public var spinTransfer = 0.0
    /// A cushion bounce adds this share of the english (`Spin.side` × the
    /// launch speed) along the cushion, before the bounce loss.
    public var sideGain = 0.0
    /// The english kept after each cushion bounce.
    public var sideRetention = 1.0
    /// English pushes along a cushion by at most this share of the bounce's
    /// normal impulse, as friction would.
    public var sideGrip = 0.0

    // MARK: Obstacles (leniency)

    /// An obstacle's collision body is its drawn shape inset by this, so a
    /// ball that brushes a drawn corner slips past.
    public var obstacleInset = 30.0
    /// The inset body's convex corners are rounded by this, so a ball that
    /// clips a corner glances off instead of kicking off at a wild angle.
    public var cornerRadius = 60.0
    /// A kicker adds this speed (units/s) along its normal on every hit.
    public var kickerBoost = 3000.0
    /// A kicker sends a ball off at least this fast along its normal
    /// (units/s), however slowly it arrived, so a hit reads as a kick and
    /// not a wall. Each kicker does it once a shot; later hits get only
    /// `kickerBoost`. 0 leaves only `kickerBoost`.
    public var kickerMinSpeed = 0.0
    /// A slope zone's constant push (units/s²).
    public var slopePush = 4000.0

    // MARK: Capture (leniency)

    /// A ball whose center comes this close to a pocket's center drops.
    public var pocketCaptureRadius = 300.0
    /// A ball whose center comes this close to the cup's center drops, if
    /// it's no faster than `maxCaptureSpeed`. Bigger than the drawn cup.
    public var cupCaptureRadius = 330.0
    /// Inside this radius a slow ball is pulled toward the cup's center, so
    /// a putt that dies on the lip drops instead of resting there.
    public var cupPullRadius = 500.0
    /// The pull's acceleration (units/s²) at `cupPullRadius`.
    public var cupPull = 3000.0
    /// The pull at `cupCaptureRadius` and inside it (units/s²). Between the
    /// two radii it rises linearly from `cupPull`, like a well, so a ball
    /// rolling by the lip curves in harder the closer it passes. nil is
    /// `cupPull`: an even pull, as before the knob existed.
    public var cupPullCenter: Double?
    /// A ball rolling dead at the cup's center drops at up to this speed
    /// (units/s); faster, it lips out.
    public var maxCaptureSpeed = 4000.0
    /// A ball whose line only grazes the capture radius drops at up to this
    /// speed. Between the two, the limit falls with the square of how far
    /// the ball's line passes from the center, as a real cup's does: a
    /// firm, centered putt drops, a firm one that clips the rim doesn't.
    /// Equal to `maxCaptureSpeed`, every line has the same limit.
    public var cupEdgeCaptureSpeed = 4000.0
    /// A lip-out turns the ball away from the cup's center by this fraction
    /// of its speed, sideways, once per crossing. Its speed is kept.
    public var lipOutDeflection = 0.15

    public init() {}
}
