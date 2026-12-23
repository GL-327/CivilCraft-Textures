#version 330
#extension GL_ARB_separate_shader_objects : require

#ifdef GLINT
#include <minecraft:globals.glsl>
#endif
#include <minecraft:fog.glsl>
#include <minecraft:dynamictransforms.glsl>
#include <minecraft:oit.glsl>

uniform sampler2D Sampler0;

#ifdef GLINT
uniform sampler2D GlintSampler;
#endif

#ifndef OIT_ALPHA_ONLY
layout(location = 0) in float sphericalVertexDistance;
layout(location = 1) in float cylindricalVertexDistance;
#endif
layout(location = 2) in vec4 vertexColor;
#ifndef OIT_ALPHA_ONLY
layout(location = 3) in vec4 lightMapColor;
layout(location = 4) in vec4 overlayColor;
#endif
layout(location = 5) in vec2 texCoord0;
#ifdef GLINT
layout(location = 6) in vec2 texCoordGlint;
#endif

#ifndef OIT_ALPHA_ONLY
layout(location = 0) out vec4 fragColor;

// CivilCraft: the light in a doorway. The picture is the half of the world ahead of somebody who has just stepped through, taken from
// the middle of the doorway at eye height and pressed flat: what lies in direction (x right, y up, z ahead) is at (x, y). Under it is
// the same again at half the size, which holds how near each thing is as 1 / (1 + blocks / 6), and nothing for the sky. A look from
// anywhere is walked out from the doorway until it meets something, so near things pass in front of far ones as people walk by.
layout(location = 7) flat in ivec3 civilcraftDoor;
layout(location = 8) in vec2 civilcraftAcross;
layout(location = 9) in vec3 civilcraftSeen;
layout(location = 10) flat in vec3 civilcraftFace;
layout(location = 11) flat in vec3 civilcraftColour;

const float CIVILCRAFT_PICTURE = 256.0;
const float CIVILCRAFT_EYE = 1.62;
const int CIVILCRAFT_STEPS = 44;

float civilcraftHash(vec2 p) {
    return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float civilcraftNoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(civilcraftHash(i), civilcraftHash(i + vec2(1.0, 0.0)), f.x),
        mix(civilcraftHash(i + vec2(0.0, 1.0)), civilcraftHash(i + vec2(1.0, 1.0)), f.x), f.y);
}

vec3 civilcraftPicture(vec3 way, float blur) {
    vec2 at = clamp((0.5 + 0.49 * vec2(way.x, -way.y)) * CIVILCRAFT_PICTURE, 0.5, CIVILCRAFT_PICTURE - 0.5);
    vec2 texel = blur > 0.0 ? at : floor(at) + 0.5;
    return textureLod(Sampler0, (vec2(civilcraftDoor.yz) + texel) / vec2(textureSize(Sampler0, 0)), blur).rgb;
}

float civilcraftReach(vec3 way) {
    vec2 at = clamp((0.5 + 0.49 * vec2(way.x, -way.y)) * CIVILCRAFT_PICTURE * 0.5, 0.5, CIVILCRAFT_PICTURE * 0.5 - 0.5);
    float near = texelFetch(Sampler0, civilcraftDoor.yz + ivec2(0, int(CIVILCRAFT_PICTURE)) + ivec2(at), 0).r;
    return near < 0.002 ? 1.0e6 : 6.0 * (1.0 / near - 1.0);
}

/** Which way the thing lies, from where the picture was taken, that a look from {@code from} along {@code way} meets. */
vec3 civilcraftMeets(vec3 from, vec3 way) {
    float before = 0.0;
    for (int i = 1; i < CIVILCRAFT_STEPS; i++) {
        float at = 3.0 * (float(CIVILCRAFT_STEPS) / float(CIVILCRAFT_STEPS - i) - 1.0);
        vec3 there = from + way * at;
        float far = length(there);
        float past = far - civilcraftReach(there / far);
        if (past > 0.0 && past < 0.6 + (at - before) * 1.6) {
            for (int j = 0; j < 5; j++) {
                float middle = (before + at) * 0.5;
                there = from + way * middle;
                far = length(there);
                if (far > civilcraftReach(there / far)) {
                    at = middle;
                } else {
                    before = middle;
                }
            }
            return normalize(from + way * at);
        }
        before = at;
    }
    return way;
}

vec4 civilcraftThrough() {
    vec3 look = normalize(civilcraftSeen);
    vec3 face = normalize(civilcraftFace);
    face = dot(look, face) > 0.0 ? -face : face;
    vec3 right = normalize(cross(vec3(0.0, 1.0, 0.0), face));
    // How wide and high the doorway is comes from how fast both ways of counting run across the screen.
    float along = dot(civilcraftSeen, right);
    vec2 size = vec2(length(vec2(dFdx(along), dFdy(along))) / max(1.0e-7, length(vec2(dFdx(civilcraftAcross.x), dFdy(civilcraftAcross.x)))),
        length(vec2(dFdx(civilcraftSeen.y), dFdy(civilcraftSeen.y))) / max(1.0e-7, length(vec2(dFdx(civilcraftAcross.y), dFdy(civilcraftAcross.y)))));
    size = clamp(size, 0.5, 40.0);
    #ifdef GLINT
    float time = GameTime * 1200.0;
    #else
    float time = 0.0;
    #endif

    vec2 at = vec2(civilcraftAcross.x - 0.5, 0.5 - civilcraftAcross.y) * size;
    // One over somebody's head would show nothing but sky, so they look through it as if they stood at its sill. Through a ring they
    // look as if it hung at the height of their eyes.
    float over = civilcraftSeen.y - at.y - (civilcraftDoor.x == 2 ? 0.0 : size.y * 0.5 - CIVILCRAFT_EYE);
    look = normalize(civilcraftSeen - vec3(0.0, clamp(over, 0.0, 6.0), 0.0));
    // The light is in pixels of a sixteenth like everything else in the game.
    vec2 spot = (floor(at * 16.0) + 0.5) / 16.0;
    float inside;
    if (civilcraftDoor.x == 2) {
        inside = size.x * 0.5 - length(spot);
        if (inside < 0.0) {
            discard;
        }
    } else {
        vec2 rim = abs(spot) - size * 0.5 + 0.7;
        inside = 0.7 - length(max(rim, 0.0)) - min(max(rim.x, rim.y), 0.0);
    }
    float flame = civilcraftNoise(spot * 1.6 + vec2(time * 0.31, -time * 0.55)) * 0.62 + civilcraftNoise(spot * 4.3 + vec2(-time * 0.6, time * 0.9)) * 0.38;
    float reach = 0.16 + 1.15 * flame * flame;
    float glow = 1.0 - smoothstep(0.0, reach, inside);
    float core = 1.0 - smoothstep(0.0, 0.10 + 0.16 * flame, inside);

    vec3 way = vec3(dot(look, right), look.y, max(0.02, -dot(look, face)));
    // It bends towards its rim and slow rings run over it.
    vec2 out_ = spot / max(0.4, length(spot));
    float bend = glow * glow * 0.45 + sin(length(spot) * 5.0 - time * 2.4) * 0.007 * smoothstep(0.0, 0.6, inside);
    way = normalize(vec3(way.xy - out_ * bend, way.z));
    float texels = length(vec2(dFdx(civilcraftAcross.x), dFdy(civilcraftAcross.x))) * CIVILCRAFT_PICTURE * 0.5;
    float blur = clamp(log2(max(texels, 1.0e-4)), 0.0, 2.0);
    vec3 meets = civilcraftMeets(vec3(at.x, at.y + size.y * 0.5 - CIVILCRAFT_EYE, 0.0), way);
    float split = 0.004 + glow * 0.03;
    vec3 there = vec3(civilcraftPicture(normalize(meets + vec3(out_ * split, 0.0)), blur).r, civilcraftPicture(meets, blur).g,
        civilcraftPicture(normalize(meets - vec3(out_ * split, 0.0)), blur).b);

    vec3 colour = civilcraftColour;
    float veil = civilcraftNoise(spot * vec2(0.7, 0.45) + vec2(time * 0.05, time * 0.22));
    there = mix(there, colour, 0.05 + 0.10 * smoothstep(0.55, 0.95, veil));
    there = mix(there, colour * (0.75 + 0.5 * flame), glow * 0.88);
    there += (colour * 0.5 + 0.5) * core * 0.75;
    // A mote lights up here and there and is gone.
    vec2 cell = floor(at * 8.0);
    float spark = civilcraftHash(cell + floor(time * 1.7 + civilcraftHash(cell) * 9.0) * 3.1);
    there += (colour * 0.6 + 0.4) * step(0.9975, spark) * fract(time * 1.7 + civilcraftHash(cell) * 9.0 + 0.0001);
    return vec4(clamp(there, 0.0, 1.0), 1.0);
}
#endif

#ifndef OIT_ALPHA_ONLY
vec4 calculateFinalColor(vec4 color) {
    color.rgb = mix(overlayColor.rgb, color.rgb, overlayColor.a);
    color *= lightMapColor;

    #ifdef GLINT
    vec4 glintColor = GlintAlpha * texture(GlintSampler, texCoordGlint);// Glint color modulator?
    // Matches BlendFuntion.GLINT
    color.rgb += glintColor.rgb * glintColor.rgb;
    #endif

    color = apply_fog(color, sphericalVertexDistance, cylindricalVertexDistance, FogEnvironmentalStart, FogEnvironmentalEnd, FogRenderDistanceStart, FogRenderDistanceEnd, FogColor);

    #ifdef OIT_ACCUMULATE
    color = sampleColorForAccumulation(color);
    #endif

    return color;
}
#endif

void main() {
    #ifndef OIT_ALPHA_ONLY
    if (civilcraftDoor.x != 0) {
        vec4 through = apply_fog(civilcraftThrough(), sphericalVertexDistance, cylindricalVertexDistance, FogEnvironmentalStart, FogEnvironmentalEnd, FogRenderDistanceStart, FogRenderDistanceEnd, FogColor);
        #ifdef OIT_ACCUMULATE
        through = sampleColorForAccumulation(through);
        #endif
        fragColor = through;
        return;
    }
    #endif
    vec4 color = texture(Sampler0, texCoord0);
    #ifdef ALPHA_CUTOUT
    if (color.a < ALPHA_CUTOUT) {
        discard;
    }
    #endif

    color *= vertexColor * ColorModulator;

    #ifdef GLINT
    color.a = max(color.a, GlintAlpha);
    #endif

    #ifdef OIT_ALPHA_ONLY
    executeAlphaOnlyPhase(gl_FragCoord.z, color.a);
    #else
    fragColor = calculateFinalColor(color);
    #endif
}
