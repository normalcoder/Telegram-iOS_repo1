#include <metal_stdlib>
using namespace metal;

struct VertexIn {
    float2 position;
    float2 uv;
};

struct VertexOut {
    float4 position [[position]];
    float2 uv;
};

vertex VertexOut vertex_main(const device VertexIn *vertices [[buffer(0)]],
                             unsigned int           vid      [[vertex_id]])
{
    VertexOut out;
    out.position = float4(vertices[vid].position, 0.0, 1.0);
    out.uv       = vertices[vid].uv;
    return out;
}

float sdRoundRect(float2 p, float2 halfSize, float r)
{
    float2 q = abs(p) - (halfSize - float2(halfSize.y));
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

float2 sdRoundRectNormal(float2 p, float2 halfSize, float r)
{
    const float eps = 0.5;
    float dx = sdRoundRect(p + float2(eps, 0.0), halfSize, r)
             - sdRoundRect(p - float2(eps, 0.0), halfSize, r);
    float dy = sdRoundRect(p + float2(0.0, eps), halfSize, r)
             - sdRoundRect(p - float2(0.0, eps), halfSize, r);

    float2 g   = float2(dx, dy);
    float  lenG = length(g);
    if (lenG < 1e-5) {
        return float2(0.0, 1.0);
    }
    return g / lenG;
}

float rand(float2 co)
{
    float2 k = float2(12.9898, 78.233);
    float  t = dot(co, k);
    return fract(sin(t) * 43758.5453123);
}

inline float3 sampleCombinedColor(texture2d<float> sceneTex,
                                  texture2d<float> overlayTex,
                                  texture2d<float> nonSelectedTex,
                                  sampler          sceneSampler,
                                  float2           sceneUV,
                                  float2           overlayUV,
                                  float            overlayVisibility,
                                  float            nonSelectedVisibility)
{
    sceneUV   = clamp(sceneUV,   float2(0.0), float2(1.0));
    overlayUV = clamp(overlayUV, float2(0.0), float2(1.0));

    float3 sceneColor = sceneTex.sample(sceneSampler, sceneUV).rgb;

    float4 overlaySample    = overlayTex.sample(sceneSampler, overlayUV);
    float3 overlayRGBPremul = overlaySample.rgb * overlayVisibility;
    float  overlayAlpha     = overlaySample.a   * overlayVisibility;

    float4 nonSelSample    = nonSelectedTex.sample(sceneSampler, overlayUV);
    float3 nonSelRGBPremul = nonSelSample.rgb * nonSelectedVisibility;
    float  nonSelAlpha     = nonSelSample.a   * nonSelectedVisibility;

    float3 outColor = sceneColor;
    outColor = outColor * (1.0 - nonSelAlpha) + nonSelRGBPremul;
    outColor = outColor * (1.0 - overlayAlpha) + overlayRGBPremul;
    return outColor;
}

fragment float4 fragment_main(VertexOut        in                 [[stage_in]],
                              texture2d<float> sceneTex           [[texture(0)]],
                              texture2d<float> overlayTex         [[texture(1)]],
                              texture2d<float> nonSelectedTex     [[texture(2)]],
                              sampler          sceneSampler       [[sampler(0)]],
                              constant float  &refractionStrength [[buffer(1)]],
                              constant float2 &lensCenter         [[buffer(2)]],
                              constant float2 &viewSize           [[buffer(3)]],
                              constant float2 &lensHalfSizePts    [[buffer(4)]],
                              constant float  &lensZoomProgress   [[buffer(5)]])  // ⬅️ НОВОЕ
{
    float2 dirUV  = in.uv - lensCenter;
    float2 dirPts = float2(dirUV.x * viewSize.x, dirUV.y * viewSize.y);

    float2 sceneUV   = in.uv;
    float2 overlayUV = in.uv;

    float cornerRadius = lensHalfSizePts.y;
    float sd = sdRoundRect(dirPts, lensHalfSizePts, cornerRadius);
    bool  inLens   = (sd <= 0.0);
    float lensMask = smoothstep(0.0, -1.0, sd);  // 1 внутри, 0 снаружи
    float progress = clamp(lensZoomProgress, 0.0, 1.0);

    float rimWidth     = 10.0;
    float stretchWidth = 12.6;
    bool  inStretch    = (sd <= 0.0 && sd >= -stretchWidth);

    float2 n = sdRoundRectNormal(dirPts, lensHalfSizePts, cornerRadius);

    if (inStretch) {
        float2 pOrig;
        pOrig.x = (overlayUV.x - lensCenter.x) * viewSize.x;
        pOrig.y = (overlayUV.y - lensCenter.y) * viewSize.y;

        float reflDepth = rimWidth * 1.2;
        float2 pPull = dirPts - n * reflDepth;

        float vStretch = clamp((sd + stretchWidth) / stretchWidth, 0.0, 1.0);

        float warpStrength = 1.0;
        float w = warpStrength * pow(vStretch, 1.5);
        w = clamp(w, 0.0, 1.0);
        
        w *= progress;

        float2 pWarp = mix(pOrig, pPull, w);

        overlayUV.x = lensCenter.x + pWarp.x / viewSize.x;
        overlayUV.y = lensCenter.y + pWarp.y / viewSize.y;
    }

    overlayUV = clamp(overlayUV, float2(0.0), float2(1.0));

//    float overlayVisibility = 1.0;
    float overlayVisibility      = lensMask;         // selected: внутри
    float nonSelectedVisibility  = 1.0 - lensMask;   // nonSelected: снаружи

    float3 combined = sampleCombinedColor(sceneTex,
                                          overlayTex,
                                          nonSelectedTex,
                                          sceneSampler,
                                          sceneUV,
                                          overlayUV,
                                          overlayVisibility,
                                          nonSelectedVisibility);

    if (inLens) {
        float zoomBase      = 101.0 / 90.0;
        float zoomEdgeWidth = 7.0;

        float zoomEdgeT      = clamp((sd + zoomEdgeWidth) / zoomEdgeWidth, 0.0, 1.0);
        float zoomEdgeFactor = zoomEdgeT * zoomEdgeT;

        // "радиальный" зум, как у тебя было
        float zoomRadial = mix(zoomBase, zoomBase * 0.6, zoomEdgeFactor);

//        float progress = clamp(lensZoomProgress, 0.0, 1.0);
        float zoom = mix(1.0, zoomRadial, progress);

        float2 localUV = in.uv - lensCenter;
        localUV *= zoom;
        float2 zoomedSceneUV = clamp(lensCenter + localUV, float2(0.0), float2(1.0));

        float3 combinedNoCA = sampleCombinedColor(sceneTex,
                                                  overlayTex,
                                                  nonSelectedTex,
                                                  sceneSampler,
                                                  zoomedSceneUV,
                                                  overlayUV,
                                                  overlayVisibility,
                                                  nonSelectedVisibility);

        float2 caDirScene = float2(0.0);
        float  lenDirUV   = length(dirUV);
        if (lenDirUV > 0.0) {
            caDirScene = dirUV / lenDirUV;
        }

//        float caEdgeWidth = 10.0; // зона, где растёт CA, в поинтах
//        // sd = -caEdgeWidth -> 0, sd = 0 -> 1
//        float tCA = clamp((sd + caEdgeWidth) / caEdgeWidth, 0.0, 1.0);
//
//        float maxCAScene = 0.01;
//        float caStrength = maxCAScene * tCA * tCA;
//        float2 caOffsetScene = caDirScene * caStrength;

        float caEdgeWidth = 10.0;
        float tCA = clamp((sd + caEdgeWidth) / caEdgeWidth, 0.0, 1.0);

        float maxCASceneVert  = 0.025;
        float maxCASceneHoriz = 0.025;

        float vertWeight  = fabs(n.x);
        float horizWeight = fabs(n.y);

        float maxCASceneLocal = vertWeight * maxCASceneVert +
                                horizWeight * maxCASceneHoriz;

        float caStrength = maxCASceneLocal * tCA * tCA;
        
//        caStrength *= progress;

        float2 caOffsetScene = caDirScene * caStrength;

        float3 caCombinedColor = float3(0.0);
        float3 weight          = float3(0.0);

        // 1) Red
        {
            float  s = -1.0;
            float2 uvScene   = clamp(zoomedSceneUV + caOffsetScene * s, float2(0.0), float2(1.0));
            float2 uvOverlay = clamp(overlayUV      + caOffsetScene * s, float2(0.0), float2(1.0));
            float3 c = sampleCombinedColor(sceneTex, overlayTex, nonSelectedTex,
                                           sceneSampler,
                                           uvScene, uvOverlay,
                                           overlayVisibility, nonSelectedVisibility);
            float3 band = float3(1.0, 0.0, 0.0);
            caCombinedColor += c * band;
            weight          += band;
        }
        // 2) orange
        {
            float  s = -0.66;
            float2 uvScene   = clamp(zoomedSceneUV + caOffsetScene * s, float2(0.0), float2(1.0));
            float2 uvOverlay = clamp(overlayUV      + caOffsetScene * s, float2(0.0), float2(1.0));
            float3 c = sampleCombinedColor(sceneTex, overlayTex, nonSelectedTex,
                                           sceneSampler,
                                           uvScene, uvOverlay,
                                           overlayVisibility, nonSelectedVisibility);
            float3 band = float3(1.0, 0.5, 0.0);
            caCombinedColor += c * band;
            weight          += band;
        }
        // 3) yellow
        {
            float  s = -0.33;
            float2 uvScene   = clamp(zoomedSceneUV + caOffsetScene * s, float2(0.0), float2(1.0));
            float2 uvOverlay = clamp(overlayUV      + caOffsetScene * s, float2(0.0), float2(1.0));
            float3 c = sampleCombinedColor(sceneTex, overlayTex, nonSelectedTex,
                                           sceneSampler,
                                           uvScene, uvOverlay,
                                           overlayVisibility, nonSelectedVisibility);
            float3 band = float3(1.0, 1.0, 0.0);
            caCombinedColor += c * band;
            weight          += band;
        }
        // 4) green
        {
            float  s = 0.0;
            float2 uvScene   = clamp(zoomedSceneUV + caOffsetScene * s, float2(0.0), float2(1.0));
            float2 uvOverlay = clamp(overlayUV      + caOffsetScene * s, float2(0.0), float2(1.0));
            float3 c = sampleCombinedColor(sceneTex, overlayTex, nonSelectedTex,
                                           sceneSampler,
                                           uvScene, uvOverlay,
                                           overlayVisibility, nonSelectedVisibility);
            float3 band = float3(0.0, 1.0, 0.0);
            caCombinedColor += c * band;
            weight          += band;
        }
        // 5) light blue
        {
            float  s = 0.33;
            float2 uvScene   = clamp(zoomedSceneUV + caOffsetScene * s, float2(0.0), float2(1.0));
            float2 uvOverlay = clamp(overlayUV      + caOffsetScene * s, float2(0.0), float2(1.0));
            float3 c = sampleCombinedColor(sceneTex, overlayTex, nonSelectedTex,
                                           sceneSampler,
                                           uvScene, uvOverlay,
                                           overlayVisibility, nonSelectedVisibility);
            float3 band = float3(0.0, 1.0, 1.0);
            caCombinedColor += c * band;
            weight          += band;
        }
        // 6) blue
        {
            float  s = 0.66;
            float2 uvScene   = clamp(zoomedSceneUV + caOffsetScene * s, float2(0.0), float2(1.0));
            float2 uvOverlay = clamp(overlayUV      + caOffsetScene * s, float2(0.0), float2(1.0));
            float3 c = sampleCombinedColor(sceneTex, overlayTex, nonSelectedTex,
                                           sceneSampler,
                                           uvScene, uvOverlay,
                                           overlayVisibility, nonSelectedVisibility);
            float3 band = float3(0.0, 0.4, 1.0);
            caCombinedColor += c * band;
            weight          += band;
        }
        // 7) violet
        {
            float  s = 1.0;
            float2 uvScene   = clamp(zoomedSceneUV + caOffsetScene * s, float2(0.0), float2(1.0));
            float2 uvOverlay = clamp(overlayUV      + caOffsetScene * s, float2(0.0), float2(1.0));
            float3 c = sampleCombinedColor(sceneTex, overlayTex, nonSelectedTex,
                                           sceneSampler,
                                           uvScene, uvOverlay,
                                           overlayVisibility, nonSelectedVisibility);
            float3 band = float3(0.6, 0.0, 1.0);
            caCombinedColor += c * band;
            weight          += band;
        }

        weight = max(weight, float3(1e-3));
        caCombinedColor /= weight;

        combined = mix(combinedNoCA, caCombinedColor, lensMask);
    }

//    return float4(combined, 1.0);
    
    float outA = saturate(lensMask);

    // premultiplied alpha: rgb * a
    float3 outRGB = combined * outA;

    return float4(outRGB, outA);

}
