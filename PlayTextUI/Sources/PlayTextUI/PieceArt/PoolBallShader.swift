//
//  PoolBallShader.swift
//  PlayTextUI
//
//  8-Ball's table balls on the GPU (Phase 15.6 Part B): one shared shader
//  that paints each ball's skin through its orientation (`a_rot`, set per
//  sprite as it rolls) and lights it from the top left, the same math as
//  `PoolBallRaster`. Also the skins as textures and the contact shadow under
//  each ball. The slots and the spin pad keep PieceArt's CPU ball.
//

import simd
import SpriteKit
import UIKit

@MainActor
public enum PoolBallShader {

    /// The per-sprite orientation attribute and the rim's uniform, as the
    /// source names them.
    public static let rotationAttribute = "a_rot"
    static let rimUniform = "u_aa"
    /// `u_aa` before the scene sets it: a 36 px radius (a table ball on a
    /// 3× phone). `smoothstep` over an empty range is undefined.
    static let startingRadius: Float = 36
    /// Clear pixels around the shadow's ellipse, so its antialiased edge
    /// isn't cut by the texture's.
    static let shadowMargin: CGFloat = 1

    /// `docs/design/arcade/reference/PoolBallShader.fsh`'s math, with
    /// `PoolBallRaster`'s constants written in, so tuning one tunes the
    /// table, the bubble and the slots alike. Written in the plainest GLSL
    /// SpriteKit translates to Metal: one `main` with no helper function, no
    /// early `return` and no `?:`. The `.fsh` as first ported drew the bare
    /// texture on the phone, SpriteKit's fallback for a shader that doesn't
    /// compile (2026-12-07). So:
    /// - outside the circle the rim's alpha is already 0, so there's no branch;
    /// - the crescent is a `step`, and the highlight uses
    ///   reflect(-L, n).z = 2 (n · L) n.z - L.z;
    /// - as `PoolBallRaster` does, the lit color is clamped to 1 before the
    ///   alpha, so the highlight doesn't glow through a fade;
    /// - it multiplies by `v_color_mix.a`, the node's alpha (its parents'
    ///   included), which a custom shader otherwise drops, so pots, the
    ///   placement and the snap still fade.
    static var source: String {
        typealias R = PoolBallRaster
        let light = R.light
        return """
    void main() {
        vec2 p = v_tex_coord * 2.0 - 1.0;
        float r2 = dot(p, p);
        vec3 n = vec3(p, sqrt(1.0 - min(r2, 1.0)));
        vec3 u = -a_rot.xyz;
        vec3 b = n + 2.0 * cross(u, cross(u, n) + a_rot.w * n);
        vec2 uv = vec2(atan(b.y, b.x) / 6.2831853 + 0.5,
                       asin(clamp(b.z, -1.0, 1.0)) / 3.1415927 + 0.5);
        vec3 skin = texture2D(u_texture, uv).rgb;
        vec3 L = vec3(\(glsl(light.x)), \(glsl(light.y)), \(glsl(light.z)));
        float nl = dot(n, L);
        float shade = mix(\(glsl(R.crescentShade)), 1.0, step(\(glsl(R.crescentStep)), nl));
        float spec = smoothstep(\(glsl(R.highlightStart)), \(glsl(R.highlightEnd)), 2.0 * nl * n.z - L.z);
        float alpha = 1.0 - smoothstep(1.0 - u_aa, 1.0, sqrt(r2));
        vec3 lit = min(skin * shade + vec3(spec * \(glsl(R.highlightStrength))), vec3(1.0));
        gl_FragColor = vec4(lit, 1.0) * (alpha * v_color_mix.a);
    }
    """
    }

    /// A float literal GLSL reads as one: `Float`'s description always has a
    /// point ("1.0", "0.78").
    private static func glsl(_ x: Float) -> String {
        "\(x)"
    }

    /// Every table ball's shader. Every shaded ball is the table's size, so
    /// one `u_aa` serves them all (`setRimSoftening`).
    public static let shared: SKShader = {
        let rim = SKUniform(name: rimUniform, float: PoolBallRaster.rimSoftening / startingRadius)
        let shader = SKShader(source: source, uniforms: [rim])
        shader.attributes = [SKAttribute(name: rotationAttribute, type: .vectorFloat4)]
        return shader
    }()

    /// Sets the rim's softening for balls `radius` pixels across their
    /// radius: `p` spans -1…1, so 1.5 px is 1.5 ÷ the radius.
    public static func setRimSoftening(radiusInPixels radius: CGFloat) {
        guard radius > 0 else { return }
        shared.uniformNamed(rimUniform)?.floatValue = PoolBallRaster.rimSoftening / Float(radius)
    }

    // MARK: - Textures

    private struct SkinKey: Hashable {
        let id: Int
        let style: UIUserInterfaceStyle
    }

    private struct ShadowKey: Hashable {
        let pixelDiameter: Int
        let scale: CGFloat
        let style: UIUserInterfaceStyle
    }

    private static var skins: [SkinKey: SKTexture] = [:]
    private static var shadows: [ShadowKey: SKTexture] = [:]

    /// Ball `id`'s skin as a standalone texture (no atlas, so `v_tex_coord`
    /// spans the whole map), linear-filtered as `PoolBallRaster` samples it.
    /// No mipmaps: their level would jump where the map's edges meet. nil
    /// only if Core Graphics can't make the skin.
    public static func texture(id: Int, traits: UITraitCollection) -> SKTexture? {
        let key = SkinKey(id: id, style: traits.userInterfaceStyle)
        if let cached = skins[key] { return cached }
        guard let skin = PieceArt.poolBallSkin(id, traits: traits) else { return nil }
        let texture = SKTexture(image: skin)
        texture.filteringMode = .linear
        skins[key] = texture
        return texture
    }

    /// The contact shadow for a ball `diameter` points wide at `scale`:
    /// PieceArt's ellipse (`poolShadowSize` of the radius, `poolBallShadow`),
    /// with `shadowMargin` pixels clear around it, and the texture's size in
    /// points. nil for a ball under a pixel.
    static func shadowTexture(diameter: CGFloat, scale: CGFloat,
                              traits: UITraitCollection) -> (texture: SKTexture, size: CGSize)? {
        let scale = max(scale, 1)
        let pixels = Int((diameter * scale).rounded())
        guard pixels >= 1 else { return nil }
        let r = CGFloat(pixels) / scale / 2
        let margin = shadowMargin / scale
        let ellipse = CGSize(width: 2 * r * PieceArt.poolShadowSize.width,
                             height: 2 * r * PieceArt.poolShadowSize.height)
        let size = CGSize(width: ellipse.width + 2 * margin, height: ellipse.height + 2 * margin)
        let key = ShadowKey(pixelDiameter: pixels, scale: scale, style: traits.userInterfaceStyle)
        if let cached = shadows[key] { return (cached, size) }

        let format = UIGraphicsImageRendererFormat(for: traits)
        format.scale = scale
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let ctx = context.cgContext
            ctx.setFillColor(Theme.current.poolBallShadow.resolvedColor(with: traits).cgColor)
            ctx.fillEllipse(in: CGRect(origin: CGPoint(x: margin, y: margin), size: ellipse))
        }
        let texture = SKTexture(image: image)
        shadows[key] = texture
        return (texture, size)
    }

    // MARK: - The ball

    /// The shadow's z under its ball: a child's z adds to its parent's, and
    /// SpriteKit sorts the whole scene by that sum, so every shadow draws
    /// under every ball of the layer, and over what's under the layer.
    static let shadowZ: CGFloat = -0.5

    /// A table ball: `diameter` points wide, centered on its position, its
    /// skin turned by `orientation` in `shared`, and its contact shadow a
    /// child at `poolShadowOffset` of the radius right of and below its
    /// center (y up), so moves, scales and fades take both. Its `zRotation`
    /// stays 0: the shader does the turning. nil only if the skin can't be made.
    public static func ball(id: Int, diameter: CGFloat, orientation: simd_quatf, scale: CGFloat,
                            traits: UITraitCollection) -> SKSpriteNode? {
        guard let skin = texture(id: id, traits: traits) else { return nil }
        let ball = SKSpriteNode(texture: skin, size: CGSize(width: diameter, height: diameter))
        ball.shader = shared
        setOrientation(orientation, of: ball)
        if let shadow = shadowTexture(diameter: diameter, scale: scale, traits: traits) {
            let node = SKSpriteNode(texture: shadow.texture, size: shadow.size)
            let r = diameter / 2
            node.position = CGPoint(x: r * PieceArt.poolShadowOffset.x, y: -r * PieceArt.poolShadowOffset.y)
            node.zPosition = shadowZ
            ball.addChild(node)
        }
        return ball
    }

    /// Turns a ball from `ball(...)` to `orientation`.
    public static func setOrientation(_ orientation: simd_quatf, of ball: SKSpriteNode) {
        ball.setValue(SKAttributeValue(vectorFloat4: orientation.vector), forAttribute: rotationAttribute)
    }

    /// Drops the cached textures. `PieceArt.purge` calls it.
    static func purge() {
        skins.removeAll()
        shadows.removeAll()
    }
}
