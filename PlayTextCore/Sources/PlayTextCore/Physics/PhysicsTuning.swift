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

    // MARK: Obstacles (leniency)

    /// An obstacle's collision body is its drawn shape inset by this, so a
    /// ball that brushes a drawn corner slips past.
    public var obstacleInset = 30.0
    /// The inset body's convex corners are rounded by this, so a ball that
    /// clips a corner glances off instead of kicking off at a wild angle.
    public var cornerRadius = 60.0
    /// A kicker adds this speed (units/s) along its normal on every hit.
    public var kickerBoost = 3000.0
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
    /// The pull's acceleration (units/s²).
    public var cupPull = 3000.0
    /// A ball faster than this (units/s) lips out instead of dropping.
    public var maxCaptureSpeed = 4000.0
    /// A lip-out turns the ball away from the cup's center by this fraction
    /// of its speed, sideways, once per crossing. Its speed is kept.
    public var lipOutDeflection = 0.15

    public init() {}
}
