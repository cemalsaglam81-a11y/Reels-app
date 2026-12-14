#include <flutter/runtime_effect.glsl>
precision highp float;

uniform vec2 uSize;
uniform vec2 uStep; // 1440 piksellik görüntüde 1 pikselin uv karşılığı
uniform float exposure, contrast, highlights, shadows, whites, blacks;
uniform float temp, tint, vibrance, sat;
uniform float sharp, clarity, detail, dehaze, vignette, grain, fade;
uniform float lutAmount, blur;
uniform float cut;      // 1: arka planı değiştir
uniform vec4 cutColor;  // yeni arka plan, a=0 saydam
uniform sampler2D uImg;
uniform sampler2D uWide; // küçültülmüş kopya (netlik, sis)
uniform sampler2D uBg;   // bulanık arka plan
uniform sampler2D uMask; // kişi maskesi
uniform sampler2D uLut;  // 289x17 LUT atlası

out vec4 fragColor;

float L(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }

vec3 px(vec2 p) { return texture(uImg, clamp(p, vec2(0.0), vec2(1.0))).rgb; }

vec3 ring(vec2 p, vec2 d) {
  return (px(p + vec2(d.x, 0.0)) + px(p - vec2(d.x, 0.0)) +
          px(p + vec2(0.0, d.y)) + px(p - vec2(0.0, d.y))) * 0.25;
}

vec3 cell(float r, float g, float b) {
  return texture(uLut, vec2((b * 17.0 + r + 0.5) / 289.0, (g + 0.5) / 17.0)).rgb;
}

vec3 lut(vec3 c) {
  vec3 p = c * 16.0;
  vec3 i = min(floor(p), vec3(15.0));
  vec3 f = p - i;
  vec3 a = mix(mix(cell(i.r, i.g, i.b), cell(i.r + 1.0, i.g, i.b), f.r),
               mix(cell(i.r, i.g + 1.0, i.b), cell(i.r + 1.0, i.g + 1.0, i.b), f.r), f.g);
  vec3 z = mix(mix(cell(i.r, i.g, i.b + 1.0), cell(i.r + 1.0, i.g, i.b + 1.0), f.r),
               mix(cell(i.r, i.g + 1.0, i.b + 1.0), cell(i.r + 1.0, i.g + 1.0, i.b + 1.0), f.r), f.g);
  return mix(a, z, f.b);
}

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  vec3 c = px(uv);

  // Detay
  c += (c - ring(uv, uStep)) * sharp * 0.025;
  c += (c - ring(uv, uStep * 4.0)) * detail * 0.012;
  vec3 wide = texture(uWide, uv).rgb;
  c += (L(c) - L(wide)) * clarity * 0.007;

  // Arka plan bulanıklığı
  if (blur > 0.0) {
    float person = smoothstep(0.25, 0.75, texture(uMask, uv).r);
    c = mix(c, texture(uBg, uv).rgb, (1.0 - person) * blur * 0.01);
  }

  // Sis giderme
  float haze = min(wide.r, min(wide.g, wide.b));
  float t = max(0.35, 1.0 - haze * dehaze * 0.007);
  c = (c - 0.9) / t + 0.9;

  // Işık
  c *= pow(2.0, exposure * 0.01364);
  c.r += temp * 0.001;
  c.b -= temp * 0.001;
  c.g -= tint * 0.0008;
  float l = clamp(L(c), 0.0, 1.0);
  c += highlights * 0.0025 * smoothstep(0.35, 1.0, l)
     + shadows * 0.0025 * (1.0 - smoothstep(0.0, 0.65, l))
     + whites * 0.002 * l * l * l
     + blacks * 0.002 * (1.0 - l) * (1.0 - l) * (1.0 - l);
  c = (c - 0.5) * (1.0 + contrast * 0.006) + 0.5;

  // Renk
  float s = max(c.r, max(c.g, c.b)) - min(c.r, min(c.g, c.b));
  float g = L(c);
  c = clamp(vec3(g) + (c - vec3(g)) * (1.0 + sat * 0.01) *
      (1.0 + vibrance * 0.01 * (1.0 - clamp(s, 0.0, 1.0))), 0.0, 1.0);

  c = mix(c, lut(c), lutAmount * 0.01);

  // Efekt
  c = c * (1.0 - fade * 0.0022) + vec3(fade * 0.0013);
  c *= 1.0 - vignette * 0.008 * smoothstep(0.25, 0.75, length(uv - vec2(0.5)));
  if (grain > 0.0) {
    vec2 q = floor(uv / uStep);
    float n = fract(sin(dot(q, vec2(12.9898, 78.233))) * 43758.5453) - 0.5;
    c += vec3(n * grain * 0.0025);
  }
  c = clamp(c, 0.0, 1.0);
  float a = 1.0;
  if (cut > 0.5) {
    float subject = smoothstep(0.25, 0.75, texture(uMask, uv).r);
    a = subject + (1.0 - subject) * cutColor.a;
    c = c * subject + cutColor.rgb * (1.0 - subject) * cutColor.a;
  }
  fragColor = vec4(c, a);
}
