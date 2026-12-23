#version 330
#extension GL_ARB_separate_shader_objects : require

#include <minecraft:light.glsl>
#include <minecraft:fog.glsl>
#include <minecraft:dynamictransforms.glsl>
#include <minecraft:projection.glsl>
#include <minecraft:sample_lightmap.glsl>

layout(location = 0) in vec3 Position;
layout(location = 1) in vec4 Color;
layout(location = 2) in vec2 UV0;
layout(location = 3) in ivec2 UV1;
layout(location = 4) in ivec2 UV2;
#ifdef GLINT_SPECIAL
layout(location = 5) in vec2 UV3;
#endif
layout(location = 6) in vec3 Normal;

#ifndef OIT_ALPHA_ONLY
uniform sampler2D Sampler1;
uniform sampler2D Sampler2;

layout(location = 0) out float sphericalVertexDistance;
layout(location = 1) out float cylindricalVertexDistance;
#endif
layout(location = 2) out vec4 vertexColor;
#ifndef OIT_ALPHA_ONLY
layout(location = 3) out vec4 lightMapColor;
layout(location = 4) out vec4 overlayColor;
#endif

layout(location = 5) out vec2 texCoord0;
#ifndef OIT_ALPHA_ONLY
// CivilCraft: a doorway to another copy is one flat sprite, and item.fsh looks through it (tools/doorway.py makes the sprites).
// Eight by eight texels in each corner of the picture say which corner it is, so nothing but a doorway is ever touched: red 211,
// green 37 and in blue 40 for the top left, 41 top right, 42 bottom left, 43 bottom right, four more for a round doorway, whose
// quad ends nearer the edge. What the fragment needs: the kind and where the picture starts in the atlas, how far across and down
// the doorway it is, where it is seen from the eye, which way the doorway looks and the copy's colour.
uniform sampler2D Sampler0;
layout(location = 7) flat out ivec3 civilcraftDoor;
layout(location = 8) out vec2 civilcraftAcross;
layout(location = 9) out vec3 civilcraftSeen;
layout(location = 10) flat out vec3 civilcraftFace;
layout(location = 11) flat out vec3 civilcraftColour;

void civilcraftMark() {
    ivec2 texel = ivec2(floor(UV0 * vec2(textureSize(Sampler0, 0))));
    ivec4 mark = ivec4(round(texelFetch(Sampler0, texel, 0) * 255.0));
    civilcraftDoor = ivec3(0);
    civilcraftAcross = vec2(0.0);
    civilcraftSeen = Position;
    civilcraftFace = Normal;
    civilcraftColour = Color.rgb;
    if (mark.r == 211 && mark.g == 37 && mark.b >= 40 && mark.b < 48) {
        int corner = mark.b - 40;
        bool rounded = corner > 3;
        ivec2 side = ivec2(corner & 1, (corner >> 1) & 1);
        ivec2 inset = side * (rounded ? 254 : 251) + (1 - side) * (rounded ? 1 : 4);
        civilcraftDoor = ivec3(rounded ? 2 : 1, texel - inset);
        civilcraftAcross = vec2(side);
    }
}
#endif
#ifdef GLINT
layout(location = 6) out vec2 texCoordGlint;
#endif

void main() {
    gl_Position = ProjMat * ModelViewMat * vec4(Position, 1.0);

    #ifndef OIT_ALPHA_ONLY
    sphericalVertexDistance = fog_spherical_distance(Position);
    cylindricalVertexDistance = fog_cylindrical_distance(Position);
    #endif
    vertexColor = minecraft_mix_light(Light0_Direction, Light1_Direction, Normal, Color);
    #ifndef OIT_ALPHA_ONLY
    lightMapColor = sample_lightmap(Sampler2, UV2);
    overlayColor = texelFetch(Sampler1, UV1, 0);
    #endif

    texCoord0 = UV0;
    #ifndef OIT_ALPHA_ONLY
    civilcraftMark();
    #endif
    #ifdef GLINT
    #ifdef GLINT_SPECIAL
    texCoordGlint = (TextureMat * vec4(UV3, 0.0, 1.0)).xy;
    #else
    texCoordGlint = (TextureMat * vec4(UV0, 0.0, 1.0)).xy;
    #endif
    #endif
}
