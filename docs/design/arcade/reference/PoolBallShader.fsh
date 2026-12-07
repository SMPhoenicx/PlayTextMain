// PoolBallShader.fsh: the 8-Ball ball shader (SPEC §2a). SpriteKit SKShader source.
//
// Inputs
//   u_texture  the ball's skin: an equirectangular (2:1) image from PieceArt.poolBallSkin(id)
//   a_rot      per-sprite attribute: the ball's orientation as a quaternion (x, y, z, w),
//              mapping the ball's own frame to the scene (scene y up, z toward the viewer)
//   u_aa       uniform: rim softening, 1.5 / (diameter in pixels)
//
// Output: premultiplied color. The light is fixed in screen space and never rolls.

vec3 unrotate(vec4 q, vec3 v) {                 // rotate v by q's inverse
    vec3 u = -q.xyz;
    return v + 2.0 * cross(u, cross(u, v) + q.w * v);
}

void main() {
    vec2 p = v_tex_coord * 2.0 - 1.0;            // -1...1 across the sprite, y up
    float q = dot(p, p);
    if (q > 1.0) { gl_FragColor = vec4(0.0); return; }

    vec3 n = vec3(p, sqrt(1.0 - q));             // the pixel's point on the sphere (screen frame)
    vec3 b = unrotate(a_rot, n);                 // the same point in the ball's frame

    // Equirectangular lookup: u = longitude, v = latitude (v = 0 at the bottom).
    vec2 uv = vec2(atan(b.y, b.x) / 6.2831853 + 0.5,
                   asin(clamp(b.z, -1.0, 1.0)) / 3.1415927 + 0.5);
    vec3 skin = texture2D(u_texture, uv).rgb;

    // One fixed light, up and to the left. A single flat step makes the crescent.
    vec3 L = normalize(vec3(-0.45, 0.55, 0.7));
    float shade = dot(n, L) > 0.15 ? 1.0 : 0.78;
    float spec = smoothstep(0.965, 0.99, dot(reflect(-L, n), vec3(0.0, 0.0, 1.0)));

    float alpha = 1.0 - smoothstep(1.0 - u_aa, 1.0, sqrt(q));
    gl_FragColor = vec4(skin * shade + spec * 0.6, 1.0) * alpha;
}
