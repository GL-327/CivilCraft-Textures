#version 330
#extension GL_ARB_separate_shader_objects : require

#ifdef AFFECTED_BY_FOG_AND_LIGHT
#include <minecraft:fog.glsl>
#include <minecraft:sample_lightmap.glsl>
#endif

#include <minecraft:dynamictransforms.glsl>
#include <minecraft:projection.glsl>

layout(location = 0) in vec3 Position;
layout(location = 1) in vec4 Color;
layout(location = 2) in vec2 UV0;
#ifdef AFFECTED_BY_FOG_AND_LIGHT
layout(location = 3) in ivec2 UV2;
#endif

#ifdef AFFECTED_BY_FOG_AND_LIGHT
uniform sampler2D Sampler2;
layout(location = 0) out float sphericalVertexDistance;
layout(location = 1) out float cylindricalVertexDistance;
#endif

uniform sampler2D Sampler0;

layout(location = 2) out vec4 vertexColor;
layout(location = 3) out vec2 texCoord0;

// CivilCraft: M.I.C.A is drawn in pieces (tools/mica_pieces.py). Each piece is a glyph standing on the line of text, and two nearly
// see-through pixels at each of its corners say where that corner belongs in her picture: the corner pixel (red 202) holds its x
// and y / 4, the one beside it (red 203) the y of the piece's other edge / 4 and how many texels make a GUI pixel. The low 9 bits of
// the text colour pack bob (0..6 -> -3..+3), size (0..10 -> 50%..300% in 25% steps), and build (0..5 -> Standard, Petite, Slim,
// Tall, Curvy, Athletic). Every other glyph has no marks and is left alone.
const float CIVILCRAFT_TALL = 120.0;   // her tile, in GUI pixels at her own size
const float CIVILCRAFT_WIDE = 60.0;
const float CIVILCRAFT_FEET = 65.0;    // her feet stay this far below the line of text: the bottom edge of the screen

// CivilCraft: the corner minimap is text too (tools/minimap.py). A tile is a glyph three texels square whose corner texels are nearly
// see-through and hold the tile's column in green and its row in blue. Their red is 204 for a tile one GUI pixel across and 205 for
// one of two. Wherever the text it came in was drawn, the tile goes to its place in the top left corner of the screen, and all four
// of its corners read the one white texel in its middle, so it is a flat square of the text colour with no edge to fall between texels.
const float CIVILCRAFT_MAP_LEFT = 6.0;
const float CIVILCRAFT_MAP_TOP = 6.0;
// Red 206 is a tile of the survey chart, the big map. It has 128 tiles a side and is centred across the screen, under the boss bars
// that carry it and its legend and above the hotbar, each tile as big as the room allows.
const float CIVILCRAFT_CHART_TILES = 128.0;
const float CIVILCRAFT_CHART_TOP = 56.0;
const float CIVILCRAFT_CHART_BOTTOM = 44.0;

bool civilcraftMapTile(inout vec3 position, inout vec2 uv) {
    ivec2 size = textureSize(Sampler0, 0);
    vec2 at = UV0 * vec2(size);
    vec2 cell = fract(at);
    ivec2 corner = clamp(ivec2(floor(at)), ivec2(0), size - 1);
    ivec4 mark = ivec4(round(texelFetch(Sampler0, corner, 0) * 255.0));
    if ((mark.r != 204 && mark.r != 205 && mark.r != 206) || mark.a != 1) {
        return false;
    }
    float tile = mark.r == 205 ? 2.0 : 1.0;
    vec2 origin = vec2(CIVILCRAFT_MAP_LEFT, CIVILCRAFT_MAP_TOP);
    if (mark.r == 206) {
        float width = abs(2.0 / ProjMat[0][0]);
        float height = abs(2.0 / ProjMat[1][1]);
        tile = max(1.0, (height - CIVILCRAFT_CHART_TOP - CIVILCRAFT_CHART_BOTTOM) / CIVILCRAFT_CHART_TILES);
        origin = vec2(floor((width - tile * CIVILCRAFT_CHART_TILES) / 2.0), CIVILCRAFT_CHART_TOP);
    }
    bool left = cell.x < 0.5;
    bool top = cell.y < 0.5;
    position = vec3(origin.x + (float(mark.g) + (left ? 0.0 : 1.0)) * tile,
        origin.y + (float(mark.b) + (top ? 0.0 : 1.0)) * tile, position.z);
    ivec2 middle = corner + ivec2(left ? 1 : -1, top ? 1 : -1);
    uv = (vec2(middle) + 0.5) / vec2(size);
    return true;
}

vec3 civilcraftPlaced(vec3 position, inout vec4 colour) {
    ivec2 size = textureSize(Sampler0, 0);
    // FontTexture insets each glyph's UVs by 0.01 texels from its outer edges, so floor(at) is already the corner texel
    // and fract(at) says which corner of the quad this vertex is, regardless of how many GUI vertices came before it.
    vec2 at = UV0 * vec2(size);
    vec2 cell = fract(at);
    bool top = cell.y < 0.5;
    int across = cell.x < 0.5 ? 1 : -1;
    ivec2 corner = clamp(ivec2(floor(at)), ivec2(0), size - 1);
    ivec4 mark = ivec4(round(texelFetch(Sampler0, corner, 0) * 255.0));
    ivec4 edge = ivec4(round(texelFetch(Sampler0, clamp(corner + ivec2(across, 0), ivec2(0), size - 1), 0) * 255.0));
    if (mark.r != 202 || mark.a != 1 || edge.r != 203 || edge.a != 1 || edge.b == 0) {
        return position;
    }
    float density = float(edge.b);
    float u = float(mark.g * 4) / density;
    float v = float(mark.b * 4) / density;
    float other = float(edge.g * 4) / density;
    // The glyph stands on the line of text: its bottom corners are on it, its top ones the piece's height above it.
    float line = position.y + (top ? abs(other - v) : 0.0);
    vec2 feet = vec2(position.x - u + CIVILCRAFT_WIDE * 0.5, line + CIVILCRAFT_FEET);
    vec2 placed = vec2(position.x, feet.y - CIVILCRAFT_TALL + v);
    ivec3 raw = ivec3(round(Color.rgb * 255.0));
    ivec3 bits = raw & 7;
    int code = bits.r + bits.g * 8 + bits.b * 64;
    int bob = (code % 7) - 3;
    int rem = code / 7;
    int sizeIdx = rem % 11;
    int build = clamp(rem / 11, 0, 5);
    float scale = 0.5 + float(sizeIdx) * 0.25;
    float sx0 = 1.0, sx1 = 1.0, sy = 1.0;
    if (build == 1)      { sx0 = 0.90; sx1 = 0.84; sy = 0.84; } // Petite
    else if (build == 2) { sx0 = 0.90; sx1 = 0.80; sy = 1.00; } // Slim
    else if (build == 3) { sx0 = 1.00; sx1 = 0.92; sy = 1.10; } // Tall
    else if (build == 4) { sx0 = 1.03; sx1 = 1.18; sy = 0.99; } // Curvy
    else if (build == 5) { sx0 = 1.06; sx1 = 0.96; sy = 1.05; } // Athletic
    float sx = mix(sx0, sx1, clamp(v / CIVILCRAFT_TALL, 0.0, 1.0));
    placed.x = feet.x + (placed.x - feet.x) * sx * scale;
    placed.y = feet.y + (placed.y + float(bob) - feet.y) * sy * scale;
    ivec3 high = raw & ~7;
    vec3 restored = vec3(high) + vec3(greaterThanEqual(high, ivec3(248))) * 3.0 + 4.0;
    colour = vec4(min(restored, vec3(255.0)) / 255.0, Color.a);
    return vec3(placed, position.z);
}

void main() {
    vec4 civilcraftColour = Color;
    vec3 position = Position;
    vec2 civilcraftUv = UV0;
    if (!civilcraftMapTile(position, civilcraftUv)) {
        position = civilcraftPlaced(Position, civilcraftColour);
    }
    gl_Position = ProjMat * ModelViewMat * vec4(position, 1.0);

#ifdef AFFECTED_BY_FOG_AND_LIGHT
    sphericalVertexDistance = fog_spherical_distance(Position);
    cylindricalVertexDistance = fog_cylindrical_distance(Position);
    vertexColor = civilcraftColour * sample_lightmap(Sampler2, UV2);
#else
    vertexColor = civilcraftColour;
#endif
    texCoord0 = civilcraftUv;
}
