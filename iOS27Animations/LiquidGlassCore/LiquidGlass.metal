#include <metal_stdlib>
#include "LGShaderTypes.h"

using namespace metal;

struct LGVertexOut {
  float4 position [[position]];
  float2 unitUV;
};

vertex LGVertexOut lgVertexPassthrough(uint vid [[vertex_id]]) {
  constexpr float2 pos[4] = {
    float2(-1.0,  1.0),
    float2(-1.0, -1.0),
    float2( 1.0,  1.0),
    float2( 1.0, -1.0)
  };
  constexpr float2 uv[4] = {
    float2(0.0, 0.0),
    float2(0.0, 1.0),
    float2(1.0, 0.0),
    float2(1.0, 1.0)
  };
  LGVertexOut out;
  out.position = float4(pos[vid], 0.0, 1.0);
  out.unitUV = uv[vid];
  return out;
}

// ============================================================================
// 1. 13-tap Diamond Blur Pyramid (ported 1:1 from blur.frag, QuartzCore weights)
// ============================================================================

inline float4 blurTap(texture2d<float> img, sampler s, float2 uv, float2 texel, float x, float y, float lvl) {
  return img.sample(s, uv + float2(x, y) * texel, level(lvl));
}

fragment float4 lgBlurPyramidFragment(LGVertexOut in [[stage_in]],
                                      texture2d<float> uImage [[texture(0)]],
                                      constant LGBlurUniforms& u [[buffer(0)]]) {
  constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear, mip_filter::linear);
  float2 uv = in.unitUV;
  float2 tx = u.texelSize;
  float lvl = u.level;

  return blurTap(uImage, s, uv, tx,  0.0,  0.0, lvl) * 0.105004f
       + (blurTap(uImage, s, uv, tx, -1.0,  0.0, lvl) + blurTap(uImage, s, uv, tx, 1.0, 0.0, lvl) +
          blurTap(uImage, s, uv, tx,  0.0, -1.0, lvl) + blurTap(uImage, s, uv, tx, 0.0, 1.0, lvl)) * 0.089989f
       + (blurTap(uImage, s, uv, tx, -1.0, -1.0, lvl) + blurTap(uImage, s, uv, tx, 1.0, -1.0, lvl) +
          blurTap(uImage, s, uv, tx, -1.0,  1.0, lvl) + blurTap(uImage, s, uv, tx, 1.0,  1.0, lvl)) * 0.077120f
       + (blurTap(uImage, s, uv, tx, -2.0,  0.0, lvl) + blurTap(uImage, s, uv, tx, 2.0,  0.0, lvl) +
          blurTap(uImage, s, uv, tx,  0.0, -2.0, lvl) + blurTap(uImage, s, uv, tx, 0.0,  2.0, lvl)) * 0.056640f;
}

// ============================================================================
// 2. Progressive Blur (ported 1:1 from frost.frag)
// ============================================================================

fragment float4 lgFrostFragment(LGVertexOut in [[stage_in]],
                                texture2d<float> uImage [[texture(0)]],
                                constant LGFrostUniforms& u [[buffer(0)]]) {
  constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear, mip_filter::linear);
  constexpr float share[5] = {0.0625f, 0.125f, 0.25f, 0.5f, 1.0f};
  constexpr float reach[5] = {1.0f, 0.82f, 0.66f, 0.5f, 0.36f};

  float2 frag = in.position.xy;
  float2 q = abs(frag - u.clip.xy) - u.clip.zw + u.clipRadius;
  float distance = min(max(q.x, q.y), 0.0f) + length(max(q, 0.0f)) - u.clipRadius;
  float inside = clamp(0.5f - distance, 0.0f, 1.0f) * u.opacity;

  float radius = u.blur;
  if (u.side > 0) {
    float2 depth = (frag - u.box.xy) / u.box.zw;
    float away = (u.side == 1) ? depth.y
               : (u.side == 2) ? (1.0f - depth.x)
               : (u.side == 3) ? (1.0f - depth.y)
               : depth.x;
    float sum = 0.0f;
    for (int i = 0; i < 5; i++) {
      float part = share[i] * (1.0f - smoothstep(0.0f, reach[i], away));
      sum += part * part;
    }
    radius *= sqrt(sum);
  }

  float texels = radius * 1.6f;
  float lvl = max(0.0f, log2(texels < 2.0f ? texels * 0.5f + 1.0f : texels));
  float4 soft = uImage.sample(s, in.unitUV, level(lvl));
  float4 c = float4(soft.rgb / max(soft.a, 1e-4f), 1.0f);
  c.rgb = clamp(float3(dot(u.colorMatrix[0], c),
                       dot(u.colorMatrix[1], c),
                       dot(u.colorMatrix[2], c)), 0.0f, 1.0f);
  float4 sharp = uImage.sample(s, in.unitUV, level(0.0f));
  return mix(sharp, float4(c.rgb * soft.a, soft.a), inside);
}

// ============================================================================
// 3. Liquid Glass Main Shader (ported 1:1 from glass.frag)
// ============================================================================

constant float3 LG_LUMA = float3(0.2126f, 0.7152f, 0.0722f);
constant float LG_EXPANSION = 1.516390f;

inline float lgUnit(float v) { return clamp(v, 0.0f, 1.0f); }
inline float2 lgUnit2(float2 v) { return clamp(v, 0.0f, 1.0f); }

inline float3 lgApplyMatrix(constant float4* rows, float3 c) {
  float4 v = float4(c, 1.0f);
  return float3(dot(rows[0], v), dot(rows[1], v), dot(rows[2], v));
}

inline float3 lgCorner(float2 p, float2 halfSize, float radius) {
  float r = max(radius, 0.001f);
  float extent = r * LG_EXPANSION;
  float2 circle = clamp((LG_EXPANSION - halfSize / r) / (LG_EXPANSION - 1.0f), 0.0f, 1.0f);
  float inset = mix(extent, radius, max(circle.x, circle.y));
  float2 q = p - halfSize + inset;
  float2 u = max(float2(0.0f), (p - halfSize + extent) / extent);
  float along = length(u);
  float high = max(u.x, u.y);
  float t = high > 0.0f ? min(u.x, u.y) / high : 0.0f;
  float ease = (((-0.5398552f * t + 1.8142069f) * t - 1.9336953f) * t + 0.3369532f) * t + 0.4460091f;
  float smooth_ = along + 1.0f - 1.0f / (1.0f - t * t * lgUnit(along) * ease);
  float round_ = length(max(LG_EXPANSION * u - (LG_EXPANSION - 1.0f), 0.0f)) / LG_EXPANSION
               + 1.0f - 1.0f / LG_EXPANSION;
  float2 mixed = mix(float2(smooth_), float2(round_), circle);
  float turn = u.y > u.x ? 1.0f : -1.0f;
  float contour = mix(mixed.x, mixed.y, lgUnit(0.5f - turn + turn * t)) - 1.0f;
  float2 outside = max(float2(0.0f), q);
  float2 normal = dot(outside, outside) > 0.0f
                ? normalize(outside)
                : (q.x > q.y ? float2(1.0f, 0.0f) : float2(0.0f, 1.0f));
  return float3(min(max(q.x, q.y), 0.0f) + extent * contour, normal);
}

inline float3 lgField(float2 p, constant LGGlassUniforms& u) {
  float3 result = float3(1e4f, 0.0f, 0.0f);
  float2 slope = float2(0.0f);
  for (int i = 0; i < LG_MAX_SHAPES; i++) {
    if (i >= u.count) break;
    float2 local = p - u.shapes[i].xy;
    float2 halfSize = u.shapes[i].zw;
    float2 side = float2(local.x < 0.0f ? -1.0f : 1.0f, local.y < 0.0f ? -1.0f : 1.0f);
    float4 rad = u.radii[i];
    float radius = side.y < 0.0f
                 ? (side.x < 0.0f ? rad.x : rad.y)
                 : (side.x < 0.0f ? rad.w : rad.z);
    float3 shape = lgCorner(abs(local), halfSize, radius);
    float2 normal = shape.yz * side;
    float2 ellipse = float2(local.x, halfSize.x * local.y / max(halfSize.y, 1e-4f));
    if (u.recipe[LG_OVALIZATION] > 0.0f && dot(ellipse, ellipse) > 0.0f) {
      normal = normalize(mix(normal, normalize(ellipse), u.recipe[LG_OVALIZATION]));
    }
    float2 steep = normal;
    if (u.soft > 0.0f) {
      float half_ = min(halfSize.x, halfSize.y);
      float middle = max(0.0f, shape.x + half_);
      float round_ = lgUnit(radius / max(half_, 1e-4f)) * u.soft;
      float blurred = sqrt(middle * middle + 1.57f * round_ * round_);
      steep *= middle / max(blurred, 1e-3f);
      shape.x = blurred - half_;
    }
    if (i == 0) {
      slope = steep;
      result = float3(shape.x, normal);
    } else if (u.soft > 0.0f) {
      float spread = max(u.soft * distance(steep, slope), 1e-3f);
      float a = (result.x - shape.x) / spread;
      float t = 1.0f / (1.0f + exp(-1.702f * a));
      result = float3(
        mix(result.x, shape.x, t) - spread * 0.3989f * exp(-0.5f * a * a),
        mix(result.yz, normal, t)
      );
      slope = mix(slope, steep, t);
    } else {
      float width = max(lgUnit(0.5f - 0.5f * dot(normal, result.yz)) * u.melt, 1e-4f);
      float t = lgUnit((result.x - shape.x) * 0.5f / width + 0.5f);
      result = float3(
        mix(result.x, shape.x, t) - width * t * (1.0f - t),
        mix(result.yz, normal, t)
      );
    }
  }
  return result;
}

inline float lgLevel(float radius, float density) {
  float texels = radius * density * 1.6f;
  return max(0.0f, log2(texels < 2.0f ? texels * 0.5f + 1.0f : texels));
}

inline float3 lgPage(float2 p, float radius, texture2d<float> backdrop, sampler s, constant LGGlassUniforms& u) {
  float4 c = backdrop.sample(s, p * u.mapTransform.xy + u.mapTransform.zw, level(lgLevel(radius, u.density)));
  float3 fallbackBg = (u.tintOut != 0) ? float3(0.95f) : float3(0.14f);
  return c.rgb + fallbackBg * (1.0f - c.a);
}

inline float lgBend(float depth, float amount, float height) {
  float s = lgUnit(depth / max(height, 1e-4f));
  return amount * (1.0f - sqrt(max(0.0f, (2.0f - s) * s)));
}

inline float lgBlurAt(float dist, constant LGGlassUniforms& u) {
  float inner = lgUnit((dist - u.recipe[LG_BLUR_DEPTH]) / max(-1.0f - u.recipe[LG_BLUR_DEPTH], 1e-4f));
  float edge = lgUnit(dist + 1.0f);
  float share = mix(u.recipe[LG_BLUR_AT_0], u.recipe[LG_BLUR_AT_1], inner);
  share -= (u.recipe[LG_BLUR_AT_1] - u.recipe[LG_BLUR_AT_2]) * edge;
  share -= dist >= 0.0f ? (u.recipe[LG_BLUR_AT_2] - u.recipe[LG_BLUR_AT_3]) : 0.0f;
  return u.recipe[LG_BLUR] * share;
}

inline float3 lgLens(float2 p,
                     float3 shape,
                     texture2d<float> backdrop,
                     texture2d<float> contentTex,
                     sampler s,
                     constant LGGlassUniforms& u) {
  float2 normal = shape.yz;
  float depth = -shape.x;
  if (depth < 0.0f) return lgPage(p, 0.0f, backdrop, s, u);
  float2 local = p - u.shapes[0].xy;
  float2 ellipse = float2(local.x, u.shapes[0].z * local.y / max(u.shapes[0].w, 1e-4f));
  float2 lean = normalize(mix(normal, ellipse / max(length(ellipse), 1e-4f), 0.5f));
  float inner = lgBend(depth, u.recipe[LG_INNER_AMOUNT], u.recipe[LG_INNER_HEIGHT]);
  float warp = lgBend(depth - inner, u.recipe[LG_WARP_AMOUNT], u.recipe[LG_WARP_HEIGHT]);
  float2 half_ = u.shapes[0].zw - 0.5f * u.pixel;
  float2 from = clamp(local + inner * normal + warp * lean, -half_, half_);
  float3 c = lgPage(u.shapes[0].xy + from, u.recipe[LG_BLUR], backdrop, s, u);
  if (u.hasContent != 0) {
    float outer = lgBend(depth, u.recipe[LG_CONTENT_AMOUNT], u.recipe[LG_CONTENT_HEIGHT]);
    float label = lgBend(depth - outer, u.recipe[LG_LABEL_AMOUNT], u.recipe[LG_LABEL_HEIGHT]);
    float2 at = p + outer * normal + label * lean;
    float4 content = contentTex.sample(s, at * u.mapTransform.xy + u.mapTransform.zw, level(0.0f));
    c = c * (1.0f - content.a) + content.rgb;
  }
  return c;
}

inline float3 lgFringed(float2 p,
                        float3 shape,
                        texture2d<float> backdrop,
                        texture2d<float> contentTex,
                        sampler s,
                        constant LGGlassUniforms& u) {
  float band = u.recipe[LG_FRINGE] != 0.0f ? lgUnit(1.0f + shape.x / max(u.recipe[LG_FRINGE_BAND], 1e-4f)) : 0.0f;
  float3 c = lgLens(p, shape, backdrop, contentTex, s, u);
  if (band <= 0.0f) return c;
  float a = u.recipe[LG_FRINGE_ANGLE];
  float2 spread = u.recipe[LG_FRINGE] * float2(
    sin(a) * shape.y + cos(a) * shape.z,
    cos(a) * shape.y - sin(a) * shape.z
  );
  float3 sum = float3(0.0f);
  for (int i = -3; i <= 3; i++) {
    float sf = float(i) / 3.0f;
    float2 q = p + sf * spread;
    float3 sampleC = (i == 0) ? c : lgLens(q, lgField(q, u), backdrop, contentTex, s, u);
    sum += sampleC * float3(max(0.0f, sf), 1.0f - abs(sf), max(0.0f, -sf));
  }
  return mix(c, sum * float3(0.5f, 1.0f / 3.0f, 0.5f), band);
}

inline float3 lgTone(float3 c, constant LGGlassUniforms& u) {
  float complement = 1.0f - lgUnit(u.recipe[LG_MAX_LUMA]);
  if (complement > 0.0f) {
    float luma = dot(LG_LUMA, c);
    float scale = lgUnit(1.0f - luma * complement);
    c = mix(float3(scale * luma), scale * c, 1.0f + 0.3f * (1.0f - scale));
  }
  return lgApplyMatrix(u.faceMatrix, c);
}

inline float3 lgFace(float2 p,
                     float dist,
                     float2 normal,
                     texture2d<float> backdrop,
                     texture2d<float> contentTex,
                     sampler s,
                     constant LGGlassUniforms& u) {
  if (u.recipe[LG_LABEL_HEIGHT] > 0.0f) {
    return lgTone(lgFringed(p, float3(dist, normal), backdrop, contentTex, s, u), u);
  }
  float depth = -dist;
  float inner = lgBend(depth, u.recipe[LG_INNER_AMOUNT], u.recipe[LG_INNER_HEIGHT]);
  float3 c = lgPage(p + inner * normal, lgBlurAt(inner + dist, u), backdrop, s, u);

  if (u.recipe[LG_FILL_NORMAL] > 0.0f) {
    float3 fill = lgPage(p, u.recipe[LG_FILL_BLUR], backdrop, s, u);
    float light = u.recipe[LG_FILL_LIGHTEN];
    float dark = u.recipe[LG_FILL_DARKEN];
    c = light * max(c, fill) + dark * min(c, fill) + (1.0f - light - dark) * c;
    c = mix(c, fill, u.recipe[LG_FILL_NORMAL]);
  }

  float edge = lgUnit(dist + 1.0f);
  if (u.recipe[LG_OUTER_OPACITY] * edge > 0.0f) {
    float outer = lgBend(depth, u.recipe[LG_OUTER_AMOUNT], u.recipe[LG_OUTER_HEIGHT]);
    c = mix(c, lgPage(p + outer * normal, lgBlurAt(outer + dist, u), backdrop, s, u), u.recipe[LG_OUTER_OPACITY] * edge);
  }

  c = lgTone(c, u);

  if (u.recipe[LG_BLEED_OPACITY] > 0.0f) {
    float shift = lgBend(depth, u.recipe[LG_BLEED], u.recipe[LG_BLEED]);
    float3 beyond = lgApplyMatrix(u.bleedMatrix, lgPage(p + shift * normal, u.recipe[LG_BLEED_BLUR] * 0.5f, backdrop, s, u));
    float luma = lgUnit(dot(c, LG_LUMA));
    float amount = mix(1.0f - luma, luma, u.recipe[LG_BLEED_DARKENS]);
    amount *= amount;
    c = mix(c, beyond, amount * amount * u.recipe[LG_BLEED_OPACITY] * lgUnit(1.0f - dist));
  }
  return c;
}

inline float lgFalloff(float z) {
  z = clamp(z, -2.0f, 2.0f);
  float s = z * z;
  return lgUnit(0.5f + z * ((((-0.0005269f * s + 0.0076296f) * s - 0.0482727f) * s + 0.1836938f) * s - 0.565899f));
}

inline float lgLobe(float depth, float height, float cosine, float facing, bool hard, float pixel) {
  float t = lgUnit(depth / max(height, 1e-4f));
  float band = hard ? mix(t < 1.0f ? 1.0f : 0.0f, 1.0f - t, 0.75f) : 1.0f - t;
  band *= lgUnit(depth / pixel + 0.5f) * lgUnit((height - depth) / pixel + 0.5f);
  return band * lgUnit((facing - cosine) / max(1.0f - cosine, 1e-4f));
}

inline float lgShine(float value, float amount) {
  return value / ((1.0f - value) * (1.0f / amount - 2.0f) + 1.0f);
}

inline float lgRim(float dist, float2 normal, constant LGGlassUniforms& u) {
  float height = u.recipe[LG_RIM_HEIGHT];
  if (height <= 0.0f) return 0.0f;
  float shifted = dist + u.recipe[LG_RIM_OFFSET];
  float depth = -shifted;
  bool stroke = u.recipe[LG_RIM_OFFSET] < 0.0f && abs(height + u.recipe[LG_RIM_OFFSET]) < 0.001f;
  float covered = lgUnit(0.5f - dist / u.pixel);
  float radial = 1.0f;
  float inner = 1.0f - covered;
  if (!stroke) {
    float t = 1.0f - lgUnit(depth / height);
    radial = mix(t != 0.0f ? 1.0f : 0.0f, t, 0.75f);
    inner = lgUnit((shifted + height) / u.pixel + 0.5f);
  }
  float envelope = radial * inner * lgUnit(depth / u.pixel + 0.5f);
  float cosine = cos(u.recipe[LG_RIM_SPREAD]);
  float2 lobes = lgUnit2((float2(normal.x, -normal.x) - cosine) / max(1.0f - cosine, 1e-4f)) * envelope;
  return lgShine(lobes.x, u.recipe[LG_RIM_AMOUNT]) + lgShine(lobes.y, u.recipe[LG_RIM_AMOUNT]);
}

inline float3 lgTinted(float3 c, constant LGGlassUniforms& u) {
  float amount = u.recipe[LG_TINT_AMOUNT];
  return amount > 0.0f ? mix(c, clamp(lgApplyMatrix(u.tintMatrix, c), 0.0f, 1.0f), amount) : c;
}

inline float3 lgDeepen(float3 c, float hairline, constant LGGlassUniforms& u) {
  return c * (1.0f + u.recipe[LG_RIM_BIAS] * hairline * (3.0f - 2.0f * c));
}

fragment float4 lgGlassFragment(LGVertexOut in [[stage_in]],
                                texture2d<float> uBackdrop [[texture(0)]],
                                texture2d<float> uContent [[texture(1)]],
                                constant LGGlassUniforms& u [[buffer(0)]]) {
  constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear, mip_filter::linear);

  float2 p = in.unitUV * u.fragmentTransform.xy + u.fragmentTransform.zw;
  float3 shape = lgField(p, u);
  float dist = shape.x;
  float2 normal = shape.yz;
  float covered = lgUnit(0.5f - dist / u.pixel);

  float4 result = float4(0.0f);
  if (covered < 1.0f && u.recipe[LG_SHADOW_OPACITY] > 0.0f) {
    float d = lgField(p - float2(0.0f, u.recipe[LG_SHADOW_OFFSET]), u).x;
    float a = lgFalloff(d / max(u.recipe[LG_SHADOW_RADIUS], 1e-4f)) * u.recipe[LG_SHADOW_OPACITY];
    result = float4(float3(u.recipe[LG_SHADOW_RED], u.recipe[LG_SHADOW_GREEN], u.recipe[LG_SHADOW_BLUE]), 1.0f)
           * (u.recipe[LG_SHADOW_ALPHA] * a);
  }

  if (covered > 0.0f) {
    float3 c = lgFace(p, dist, normal, uBackdrop, uContent, s, u);
    result = mix(result, float4(lgTinted(c, u), 1.0f), covered);
  }

  if (u.recipe[LG_RING_OPACITY] > 0.0f && (covered > 0.0f || u.recipe[LG_RING_MASK] < 1.0f)) {
    float rb = max(u.recipe[LG_RING_BLUR], 1e-4f);
    float d = lgField(p - float2(0.0f, u.recipe[LG_RING_OFFSET]), u).x / rb;
    float band = lgUnit(
      lgFalloff(d * 0.70710678f) - lgFalloff((d + u.recipe[LG_RING_WIDTH] / rb) * 0.70710678f)
    );
    float ring = u.recipe[LG_RING_OPACITY] * band * mix(1.0f, covered, u.recipe[LG_RING_MASK]);
    result = result * (1.0f - ring) + float4(0.0f, 0.0f, 0.0f, ring);
  }

  float hairline = lgRim(dist, normal, u);
  if (hairline > 1e-5f) {
    float3 behind = float3(0.0f);
    float3 c = result.rgb;
    float over = hairline;
    if (result.a < 1.0f) {
      behind = lgPage(p, 0.0f, uBackdrop, s, u);
      float3 toned = lgTone(behind, u);
      toned = u.recipe[LG_RIM_BIAS] < 0.0f ? min(toned, behind) : max(toned, behind);
      toned = lgDeepen(mix(behind, toned, hairline), hairline, u);
      if (u.tintOut != 0 && u.recipe[LG_TINT_AMOUNT] > 0.0f) {
        float reached = lgUnit(0.5f - (dist + u.recipe[LG_RIM_OFFSET]) / u.pixel);
        toned = mix(toned, lgTinted(toned, u), reached);
        over = max(over, reached * u.recipe[LG_TINT_AMOUNT]);
      }
      c = lgDeepen(c, hairline, u) + toned * (1.0f - result.a);
    } else {
      c = lgDeepen(c, hairline, u);
    }
    float a = result.a + (1.0f - result.a) * over;
    result = float4(c - (1.0f - a) * behind, a);
  }

  if (u.recipe[LG_HIGHLIGHT] > 0.0f && dist < u.pixel) {
    float cosine = cos(u.recipe[LG_HIGHLIGHT_SPREAD]);
    float soft = cos(u.recipe[LG_HIGHLIGHT_SPREAD] * 0.65f);
    float light = 0.0f;
    for (float up = -1.0f; up < 2.0f; up += 2.0f) {
      light += lgShine(lgLobe(-dist, 1.0f, cosine, normal.y * up, true, u.pixel), 0.5f);
      light += lgShine(lgLobe(-dist, 8.0f, soft, normal.y * up, false, u.pixel), 0.5f * 0.15f);
    }
    light = lgUnit(light * u.recipe[LG_HIGHLIGHT]);
    float luma = dot(result.rgb, LG_LUMA);
    float3 vivid = u.recipe[LG_HIGHLIGHT_SATURATION] * (result.rgb - luma)
                 + u.recipe[LG_HIGHLIGHT_GAIN] * luma
                 + u.recipe[LG_HIGHLIGHT_LIFT] * result.a;
    result.rgb = mix(result.rgb, clamp(vivid, 0.0f, result.a), light);
  }

  if (u.recipe[LG_GLOW_FILL] + u.recipe[LG_GLOW] > 0.0f && covered > 0.0f) {
    float luma = dot(result.rgb, LG_LUMA);
    result.rgb = mix(result.rgb, luma + 1.2f * (result.rgb - luma) + 0.05f, u.recipe[LG_GLOW_FILL] * covered);
    float d = length(p - float2(u.recipe[LG_GLOW_X], u.recipe[LG_GLOW_Y])) / max(u.recipe[LG_GLOW_RADIUS], 1e-4f);
    float3 lit = (luma + 1.5f * (result.rgb - luma)) * u.recipe[LG_GLOW_GAIN];
    result.rgb = mix(result.rgb, clamp(lit, 0.0f, 1.0f), u.recipe[LG_GLOW] * covered * 0.393f * exp(-1.2f * d * d));
  }

  return clamp(result, 0.0f, 1.0f) * u.recipe[LG_OPACITY];
}

// ============================================================================
// 4. Unified Backboard (Desktop Dock/Folder + Notification) Clear Material Entrypoints
//    100% identical @glass-hq/liquid-glass 71-field optics (lgField/lgFace/lgRim/lgTone),
//    compositing over live QuartzCore backdrop outside the rounded corner SDF (zero black corners).
// ============================================================================

fragment float4 lgBackboardCopyFragment(LGVertexOut in [[stage_in]],
                                        texture2d<float> uSource [[texture(0)]],
                                        constant LGBackboardCopyUniforms& u [[buffer(0)]]) {
  constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
  float2 uv = clamp(u.srcRect.xy + in.unitUV * u.srcRect.zw, u.uvLimits.xy, u.uvLimits.zw);
  float4 c = uSource.sample(s, uv);
  return float4(c.rgb, 1.0f);
}

fragment float4 lgBackboardGlassFragment(LGVertexOut in [[stage_in]],
                                         texture2d<float> uBackdrop [[texture(0)]],
                                         texture2d<float> uContent [[texture(1)]],
                                         constant LGGlassUniforms& u [[buffer(0)]]) {
  constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear, mip_filter::linear);

  float2 p = in.unitUV * u.fragmentTransform.xy + u.fragmentTransform.zw;
  float3 shape = lgField(p, u);
  float dist = shape.x;
  float2 normal = shape.yz;
  float covered = lgUnit(0.5f - dist / u.pixel);

  float4 result = float4(0.0f);
  if (covered < 1.0f && u.recipe[LG_SHADOW_OPACITY] > 0.0f) {
    float edgeDist = min(min(p.x, u.fragmentTransform.x - p.x), min(p.y, u.fragmentTransform.y - p.y));
    float edgeFade = smoothstep(0.0f, 5.0f, edgeDist);
    float d = lgField(p - float2(0.0f, u.recipe[LG_SHADOW_OFFSET]), u).x;
    float a = lgFalloff(d / max(u.recipe[LG_SHADOW_RADIUS], 1e-4f)) * u.recipe[LG_SHADOW_OPACITY] * edgeFade;
    result = float4(float3(u.recipe[LG_SHADOW_RED], u.recipe[LG_SHADOW_GREEN], u.recipe[LG_SHADOW_BLUE]), 1.0f)
           * (u.recipe[LG_SHADOW_ALPHA] * a);
  }

  if (covered > 0.0f) {
    float3 c = lgFace(p, dist, normal, uBackdrop, uContent, s, u);
    result = mix(result, float4(lgTinted(c, u), 1.0f), covered);
  }

  if (u.recipe[LG_RING_OPACITY] > 0.0f && (covered > 0.0f || u.recipe[LG_RING_MASK] < 1.0f)) {
    float rb = max(u.recipe[LG_RING_BLUR], 1e-4f);
    float d = lgField(p - float2(0.0f, u.recipe[LG_RING_OFFSET]), u).x / rb;
    float band = lgUnit(
      lgFalloff(d * 0.70710678f) - lgFalloff((d + u.recipe[LG_RING_WIDTH] / rb) * 0.70710678f)
    );
    float ring = u.recipe[LG_RING_OPACITY] * band * mix(1.0f, covered, u.recipe[LG_RING_MASK]);
    result = result * (1.0f - ring) + float4(0.0f, 0.0f, 0.0f, ring);
  }

  float hairline = lgRim(dist, normal, u);
  if (hairline > 1e-5f) {
    float3 behind = float3(0.0f);
    float3 c = result.rgb;
    float over = hairline;
    if (result.a < 1.0f) {
      behind = lgPage(p, 0.0f, uBackdrop, s, u);
      float3 toned = lgTone(behind, u);
      toned = u.recipe[LG_RIM_BIAS] < 0.0f ? min(toned, behind) : max(toned, behind);
      toned = lgDeepen(mix(behind, toned, hairline), hairline, u);
      if (u.tintOut != 0 && u.recipe[LG_TINT_AMOUNT] > 0.0f) {
        float reached = lgUnit(0.5f - (dist + u.recipe[LG_RIM_OFFSET]) / u.pixel);
        toned = mix(toned, lgTinted(toned, u), reached);
        over = max(over, reached * u.recipe[LG_TINT_AMOUNT]);
      }
      c = lgDeepen(c, hairline, u) + toned * (1.0f - result.a);
    } else {
      c = lgDeepen(c, hairline, u);
    }
    float a = result.a + (1.0f - result.a) * over;
    result = float4(c - (1.0f - a) * behind, a);
  }

  if (u.recipe[LG_HIGHLIGHT] > 0.0f && dist < u.pixel) {
    float cosine = cos(u.recipe[LG_HIGHLIGHT_SPREAD]);
    float soft = cos(u.recipe[LG_HIGHLIGHT_SPREAD] * 0.65f);
    float light = 0.0f;
    for (float up = -1.0f; up < 2.0f; up += 2.0f) {
      light += lgShine(lgLobe(-dist, 1.0f, cosine, normal.y * up, true, u.pixel), 0.5f);
      light += lgShine(lgLobe(-dist, 8.0f, soft, normal.y * up, false, u.pixel), 0.5f * 0.15f);
    }
    light = lgUnit(light * u.recipe[LG_HIGHLIGHT]);
    float luma = dot(result.rgb, LG_LUMA);
    float3 vivid = u.recipe[LG_HIGHLIGHT_SATURATION] * (result.rgb - luma)
                 + u.recipe[LG_HIGHLIGHT_GAIN] * luma
                 + u.recipe[LG_HIGHLIGHT_LIFT] * result.a;
    result.rgb = mix(result.rgb, clamp(vivid, 0.0f, result.a), light);
  }

  float4 glass = clamp(result, 0.0f, 1.0f) * u.recipe[LG_OPACITY];
  float2 bgUV = p * u.mapTransform.xy + u.mapTransform.zw;
  float4 behind = uBackdrop.sample(s, bgUV, level(0.0f));
  return float4(glass.rgb + behind.rgb * (1.0f - glass.a), 1.0f);
}

// ============================================================================
// 5. High-Speed Native Backboardd Lens Pipeline (Zero-IPC Matrix Wire Protocol)
//    3-pass reduce + separable bilinear Gaussian blur + optical rim refraction
//    with smooth metaball bubble merging (up to 3 capsules), dispersion, dark dim,
//    color matrix toning, and anti-banding dither.
// ============================================================================

#define LG_LENS_SOFT_MERGE 13.0f

vertex float4 lgLensCoverVertex(uint i [[vertex_id]]) {
  return float4(i == 1 ? 3.0f : -1.0f, i == 2 ? 3.0f : -1.0f, 0.0f, 1.0f);
}

constexpr sampler kLGLensSmooth(coord::pixel, filter::linear, address::clamp_to_edge);

fragment float4 lgLensReduceFragment(float4 at [[position]],
                                     texture2d<float> picture [[texture(0)]],
                                     constant LGLensBlurUniforms& b [[buffer(0)]]) {
  float2 low = b.origin + 0.5f;
  float2 high = b.origin + b.size - 0.5f;
  float2 p = b.origin + at.xy * b.factor;
  if (b.factor < 1.5f) {
    return picture.sample(kLGLensSmooth, clamp(p, low, high));
  }
  int n = int(b.factor * 0.5f + 0.5f);
  float4 sum = float4(0.0f);
  for (int y = 0; y < n; ++y) {
    for (int x = 0; x < n; ++x) {
      float2 off = (float2(float(x), float(y)) - 0.5f * float(n - 1)) * 2.0f;
      sum += picture.sample(kLGLensSmooth, clamp(p + off, low, high));
    }
  }
  return sum / float(n * n);
}

fragment float4 lgLensBlurFragment(float4 at [[position]],
                                   texture2d<float> picture [[texture(0)]],
                                   constant LGLensBlurUniforms& b [[buffer(0)]]) {
  float2 low = float2(0.5f);
  float2 high = b.size - 0.5f;
  float invTwoSigmaSq = -0.5f / max(b.sigma * b.sigma, 1e-4f);
  float whole = 1.0f;
  float4 sum = picture.sample(kLGLensSmooth, clamp(at.xy, low, high));
  int reach = min(24, int(ceil(2.7f * b.sigma)));
  for (int i = 1; i <= reach; i += 2) {
    float fi = float(i);
    float one = exp(invTwoSigmaSq * fi * fi);
    float two = exp(invTwoSigmaSq * (fi + 1.0f) * (fi + 1.0f));
    float w = one + two;
    float2 off = b.step * (fi + two / max(w, 1e-6f));
    sum += w * (picture.sample(kLGLensSmooth, clamp(at.xy + off, low, high))
              + picture.sample(kLGLensSmooth, clamp(at.xy - off, low, high)));
    whole += 2.0f * w;
  }
  return sum / whole;
}

static inline float2 lgLensOnto(float2 v, float4 m) {
  return float2(dot(m.xz, v), dot(m.yw, v));
}

struct LGLensEdge {
  float depth;
  float2 outDir;
};

static inline float3 lgLensBubbleAt(float2 p, float4 b) {
  float r = min(b.z, b.w);
  float2 d = p - b.xy;
  float2 room = b.zw - r;
  d -= clamp(d, -room, room);
  float away = max(length(d), 1e-4f);
  return float3(away - r, d / away);
}

static inline LGLensEdge lgLensTogether(float2 p, constant LGLensUniforms& g) {
  float3 a = lgLensBubbleAt(p, g.bubbles[0]);
  for (int i = 1; i < g.count; ++i) {
    float3 c = lgLensBubbleAt(p, g.bubbles[i]);
    if (c.x < a.x) {
      float3 t = a;
      a = c;
      c = t;
    }
    float2 away = abs(g.bubbles[i].xy - g.bubbles[0].xy);
    float2 more = g.bubbles[i].zw - g.bubbles[0].zw;
    float s = min(LG_LENS_SOFT_MERGE,
                  max(0.0f, min(max(away.x + more.x, away.y + more.y),
                                max(away.x - more.x, away.y - more.y))));
    if (s < 0.01f) continue;
    float h = max(0.0f, s - (c.x - a.x)) / s;
    a.x -= h * h * s * 0.25f;
    a.yz += (h * 0.5f) * (c.yz - a.yz);
  }
  LGLensEdge e;
  e.depth = -a.x;
  e.outDir = dot(a.yz, a.yz) > 1e-6f ? normalize(a.yz) : float2(0.0f);
  return e;
}

static inline LGLensEdge lgLensEdgeAt(float2 p, constant LGLensUniforms& g) {
  if (g.count > 1) return lgLensTogether(p, g);
  float2 side = select(float2(1.0f), float2(-1.0f), p < 0.0f);
  float2 a = abs(p);
  float2 q = a - (g.halfSize - g.radius);
  LGLensEdge e;
  e.depth = g.radius - (all(q > 0.0f) ? length(q) : max(q.x, q.y));
  float wide = min(max(g.radius, g.band), min(g.halfSize.x, g.halfSize.y));
  float2 o = max(a - (g.halfSize - wide), 0.0f);
  e.outDir = dot(o, o) > 1e-6f ? side * normalize(o) : float2(0.0f);
  return e;
}

static inline float4 lgLensSeenAt(float2 place,
                                  float share,
                                  constant LGLensUniforms& g,
                                  texture2d<float> picture,
                                  texture2d<float> blurred,
                                  texture2d<float> soft) {
  if (g.blur <= 0.1f) return picture.sample(kLGLensSmooth, place);
  float2 texel = place / max(g.pixelsPerTexel, 1.0f);
  float4 one = blurred.sample(kLGLensSmooth, texel);
  if (g.clear <= 0.0f) {
    return mix(one, soft.sample(kLGLensSmooth, texel), share);
  }
  float4 sharp = picture.sample(kLGLensSmooth, place);
  float4 unpremul = one.a > 0.01f ? (one / one.a) * sharp.a : sharp;
  return mix(unpremul, sharp, share);
}

fragment float4 lgLensGlassFragment(float4 at [[position]],
                                    constant LGLensUniforms& g [[buffer(0)]],
                                    texture2d<float> picture [[texture(0)]],
                                    texture2d<float> blurred [[texture(1)]],
                                    texture2d<float> soft [[texture(2)]]) {
  float2 p = lgLensOnto(at.xy + g.origin, g.toPoint) + g.pointOffset;
  LGLensEdge e = lgLensEdgeAt(p, g);
  if (g.cut > 0.0f && e.depth < -g.cut) {
    return picture.sample(kLGLensSmooth, clamp(at.xy + g.origin - g.source, float2(0.5f), g.sourceSize - 0.5f));
  }

  float deep = max(e.depth, 0.0f);
  float u = saturate(1.0f - sqrt(deep * deep + 0.2f) / max(g.band, 0.01f));
  float shift = g.bend * (1.0f - sqrt(max(0.0f, 1.0f - u * u)));
  float2 seen = p / max(g.magnify, 0.01f) - e.outDir * shift;
  float2 low = float2(0.5f);
  float2 high = g.sourceSize - 0.5f;

  float2 whole = g.count > 1 ? g.bubbles[0].zw : g.halfSize;
  float side = min(whole.x, whole.y);
  float way = saturate((e.depth - 1.0f) / max(1.0f, side - 1.0f));
  bool large = g.blur > 2.2f;
  float share = g.clear;
  if (g.blur > 0.1f && g.clear <= 0.0f) {
    float r = g.blur * (0.5f + 0.5f * way);
    share = large ? (1.0f - way) : 0.42f * exp(-0.51f * r * r);
  }

  float2 basePlace = clamp(lgLensOnto(seen, g.toPixel) + g.pixelOffset - g.source, low, high);
  float4 colour = lgLensSeenAt(basePlace, share, g, picture, blurred, soft);

  float w = g.fringe > 0.01f ? saturate(1.0f - deep / max(g.fringeBand, 0.01f)) : 0.0f;
  float parts = shift * g.dispersion - g.fringe * (1.0f - sqrt(max(0.0f, 1.0f - w * w)));
  if (abs(parts) > 0.02f) {
    float2 apart = e.outDir * parts;
    float2 rPlace = clamp(lgLensOnto(seen + apart, g.toPixel) + g.pixelOffset - g.source, low, high);
    float2 bPlace = clamp(lgLensOnto(seen - apart, g.toPixel) + g.pixelOffset - g.source, low, high);
    colour.r = lgLensSeenAt(rPlace, share, g, picture, blurred, soft).r;
    colour.b = lgLensSeenAt(bPlace, share, g, picture, blurred, soft).b;
  }

  if (g.dim > 0.0f) {
    float l = g.dim * dot(colour.rgb, float3(0.2126f, 0.7152f, 0.0722f));
    colour.rgb = colour.rgb * (1.0f - l) - 0.125f * l * colour.a;
  }

  float4 x = float4(colour.rgb, colour.a);
  float3 toned = float3(dot(g.red, x), dot(g.green, x), dot(g.blue, x));
  float noise = fract(52.9829189f * fract(dot(at.xy + g.seed, float2(0.06711056f, 0.00583715f)))) - 0.5f;
  float4 glassOut = float4(clamp(toned + (noise / 255.0f) * colour.a, 0.0f, 1.0f), colour.a);

  if (g.cut > 0.0f && e.depth < 1.0f) {
    float cov = smoothstep(-0.75f, 0.75f, e.depth);
    float4 behind = picture.sample(kLGLensSmooth, clamp(at.xy + g.origin - g.source, low, high));
    return mix(behind, glassOut, cov);
  }
  return glassOut;
}
