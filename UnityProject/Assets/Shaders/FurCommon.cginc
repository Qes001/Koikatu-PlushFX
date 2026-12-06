// ============================================================================
//  PlushFX 毛绒着色器 —— 公共代码
//
//  被 PlushFX.shader 的每个 Pass 引用：
//    * 基础 Pass    -> vertBase / fragBase
//    * 绒毛壳层 Pass -> vertFur / fragFur（每个 Pass 先 #define FUR_LAYER 再引用本文件）
//    * 阴影 Pass    -> vertShadow / fragShadow
//
//  引擎：Unity 5.6.2f1（Koikatsu）。语法保持 SM3.0，KKS(2019.4) 同样可用。
// ============================================================================
#ifndef PLUSH_FX_COMMON
#define PLUSH_FX_COMMON

#include "UnityCG.cginc"
#include "Lighting.cginc"
#include "AutoLight.cginc"

// ---------------- 基础 ----------------
sampler2D _MainTex;
float4 _MainTex_ST;
float4 _Color;
sampler2D _AlphaMask;
float _UseAlphaMask;
float _Alpha;
float _UseCutoff;
float _Cutoff;

// ---------------- 卡通光照 ----------------
float4 _ShadeColor;
float _ShadeShift;
float _ShadeToony;
float _AmbientPower;

// ---------------- 毛绒 ----------------
sampler2D _FurMap;
float _FurUseMap;
sampler2D _FurMask;
float _FurLength;
float _FurDensity;
float4 _FurColor;
float4 _FurTipColor;
float _FurStrandTiling;
float _FurStrandWidth;
float _FurStrandJitter;
float _FurLengthVar;
float _FurFlow;
float _FurFlowAngle;
float _FurGravity;
float _FurShade;
float _FurSheen;
float _FurRootDark;
float _FurEdge;
float _FurOpacity;
float _FurUseAlbedo;

struct appdata_t
{
    float4 vertex   : POSITION;
    float3 normal   : NORMAL;
    float2 texcoord : TEXCOORD0;
};

struct v2f
{
    float4 pos  : SV_POSITION;
    float2 uv   : TEXCOORD0;
    float3 wN   : TEXCOORD1;
    float3 wPos : TEXCOORD2;
    UNITY_SHADOW_COORDS(3)
    UNITY_FOG_COORDS(4)
};

// ---------------------------------------------------------------- 程序化噪声
inline float PxHash21(float2 p)
{
    p = frac(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return frac(p.x * p.y);
}

inline float PxNoise(float2 p)
{
    float2 i = floor(p);
    float2 f = frac(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = PxHash21(i);
    float b = PxHash21(i + float2(1.0, 0.0));
    float c = PxHash21(i + float2(0.0, 1.0));
    float d = PxHash21(i + float2(1.0, 1.0));
    return lerp(lerp(a, b, f.x), lerp(c, d, f.x), f.y);
}

// ---------------------------------------------------------------- 毛丝
// 一个 UV 格子 = 一根毛。每根毛有自己的长度、根部偏移、粗细、存活与否，
// 这样壳层叠起来才是「一根根毛」，而不是一张连续的噪声皮。
// layer = 当前壳层 0..1，返回该处这根毛是否覆盖到这一层（0/1 之间的软边）。
// pixUV = 一个像素在 UV 空间跨多远（fwidth），用来做亚像素收敛。
inline float FurStrandMask(float2 uv, float layer, float pixUV)
{
    float tiling = max(_FurStrandTiling, 1.0);
    float2 suv  = uv * tiling;
    float2 cell = floor(suv);
    float2 f    = frac(suv) - 0.5;

    float hLen  = PxHash21(cell + 3.17);
    float hJitX = PxHash21(cell + 11.73);
    float hJitY = PxHash21(cell + 27.31);
    float hRad  = PxHash21(cell + 41.97);
    float hKeep = PxHash21(cell + 57.13);

    // 这根毛能长到多高：制造参差不齐的毛尖（0 = 全长，1 = 不变）
    float maxLayer = lerp(1.0 - saturate(_FurLengthVar), 1.0, hLen);
    if (layer > maxLayer) return 0.0;

    // 流向：随高度朝固定方向倾斜，看起来像“梳过”的毛
    float  ang  = _FurFlowAngle * 0.0174532924;
    float2 fdir = float2(cos(ang), sin(ang));
    float2 p = f
             - (float2(hJitX, hJitY) - 0.5) * _FurStrandJitter
             - fdir * (layer * _FurFlow * 0.5);

    // 截面：越高越细（毛尖收细），每根粗细略有差别
    float radius = _FurStrandWidth * 0.5 * (1.0 - layer * 0.5) * (0.55 + 0.9 * hRad);

    // 亚像素收敛：一根毛在屏幕上不足一个像素时，采样大量落空，
    // 表现就是「白噪点 + 整片透明」。这里把半径抬到至少半个像素，
    // 细丝在远处自然融成绒面（相当于毛发的 mip），而不是漏成雾。
    radius = clamp(max(radius, pixUV * tiling * 0.6), 0.02, 0.72);

    float mask = 1.0 - smoothstep(radius * 0.45, radius, length(p));

    // 稀疏：按密度丢弃一部分格子，避免整片糊住
    mask *= step(1.0 - saturate(_FurDensity), hKeep);
    return mask;
}

// 综合手绘贴图与程序化毛丝：贴图模式把灰度当“毛量”，同样按层递减
inline float FurCoverage(float2 uv, float layer, float pixUV)
{
    // 每层把毛丝错开一点：12 层如果严格重叠，叠出来的是一根根「柱子」，
    // 错开之后层与层互相遮挡，才有蓬松的绒面厚度。
    float2 jit = float2(PxHash21(float2(layer * 7.31, 1.7)), PxHash21(float2(layer * 13.7, 9.2))) - 0.5;
    float2 suv = uv + jit * (0.9 / max(_FurStrandTiling, 1.0));

    float proc = FurStrandMask(suv, layer, pixUV);
    float mapped = saturate((tex2D(_FurMap, uv).r - layer * 0.85) * 4.0);
    return lerp(proc, mapped, saturate(_FurUseMap));
}

// ---------------------------------------------------------------- 卡通光照
inline float3 PxToonShade(v2f i, float3 N, float3 albedo)
{
    float3 L = normalize(_WorldSpaceLightPos0.xyz);
    float  ndl = dot(N, L);

    float w = max(1.0 - _ShadeToony, 0.01);
    float shade = smoothstep(_ShadeShift - w, _ShadeShift + w, ndl);

    float atten = UNITY_SHADOW_ATTENUATION(i, i.wPos);
    float3 lightCol = _LightColor0.rgb * atten;
    float3 amb = UNITY_LIGHTMODEL_AMBIENT.rgb * _AmbientPower;

    float3 shadeTint = lerp(_ShadeColor.rgb, float3(1.0, 1.0, 1.0), shade);
    return albedo * (amb * shadeTint + lightCol * shade);
}

inline void PxAlphaClip(float a)
{
    clip(lerp(1.0, a - _Cutoff, _UseCutoff));
}

// ---------------------------------------------------------------- 顶点
v2f vertBase(appdata_t v)
{
    v2f o;
    UNITY_INITIALIZE_OUTPUT(v2f, o);
    o.pos  = UnityObjectToClipPos(v.vertex);
    o.uv   = TRANSFORM_TEX(v.texcoord, _MainTex);
    o.wN   = normalize(mul((float3x3)unity_ObjectToWorld, v.normal));
    o.wPos = mul(unity_ObjectToWorld, v.vertex).xyz;
    UNITY_TRANSFER_SHADOW(o, v.texcoord);
    UNITY_TRANSFER_FOG(o, o.pos);
    return o;
}

// ---------------------------------------------------------------- 基础 Pass
float4 fragBase(v2f i) : SV_Target
{
    float4 c = tex2D(_MainTex, i.uv) * _Color;
    float  mask = tex2D(_AlphaMask, i.uv).r;
    float  a = c.a * _Alpha * lerp(1.0, mask, _UseAlphaMask);
    PxAlphaClip(a);

    float3 N = normalize(i.wN);
    float3 col = PxToonShade(i, N, c.rgb);
    UNITY_APPLY_FOG(i.fogCoord, col);
    return float4(col, saturate(a));
}

// ---------------------------------------------------------------- 绒毛壳层
#ifdef FUR_LAYER

v2f vertFur(appdata_t v)
{
    v2f o;
    UNITY_INITIALIZE_OUTPUT(v2f, o);

    float  layer = FUR_LAYER;
    float3 nrm   = normalize(v.normal);

    // 轮廓权重：正对镜头 0，掠射/边缘 1。
    // 真实绒毛几乎只从轮廓和布边冒出来，正面是平的；
    // _FurEdge = 0 时退化成「整面均匀长毛」（老行为），1 时只在轮廓长毛。
    float3 wPos0 = mul(unity_ObjectToWorld, v.vertex).xyz;
    float3 wN0   = normalize(mul((float3x3)unity_ObjectToWorld, v.normal));
    float  rim   = 1.0 - saturate(dot(wN0, normalize(_WorldSpaceCameraPos - wPos0)));
    float  edgeW = lerp(1.0, saturate(pow(rim, 2.0) * 1.8), saturate(_FurEdge));

    // 重力方向（世界向下）转到物体空间，让毛尖自然下垂
    float3 downO = normalize(mul((float3x3)unity_WorldToObject, float3(0.0, -1.0, 0.0)));
    float  len   = _FurLength * layer * edgeW;
    float3 p = v.vertex.xyz
             + nrm   * len
             + downO * (len * layer * _FurGravity);

    o.pos  = UnityObjectToClipPos(float4(p, 1.0));
    o.uv   = TRANSFORM_TEX(v.texcoord, _MainTex);
    o.wN   = normalize(mul((float3x3)unity_ObjectToWorld, v.normal));
    o.wPos = mul(unity_ObjectToWorld, float4(p, 1.0)).xyz;

    UNITY_TRANSFER_SHADOW(o, v.texcoord);
    UNITY_TRANSFER_FOG(o, o.pos);
    return o;
}

float4 fragFur(v2f i) : SV_Target
{
    // 长度为 0 = 关闭毛绒，直接丢弃（省掉整套剪裁）
    if (_FurLength < 0.00001) clip(-1.0);

    const float layer = FUR_LAYER;

    float3 N = normalize(i.wN);
    float3 V = normalize(_WorldSpaceCameraPos - i.wPos);

    // 与顶点着色器一致的轮廓权重：正面少毛、轮廓多毛
    float rim   = 1.0 - saturate(dot(N, V));
    float edgeW = lerp(1.0, saturate(pow(rim, 2.0) * 1.8), saturate(_FurEdge));

    // 一个像素在 UV 空间跨多远：给毛丝做亚像素收敛用
    float pixUV = max(length(ddx(i.uv)), length(ddy(i.uv)));

    // 一根根毛丝：每根有自己的长度/偏移/粗细
    float a = FurCoverage(i.uv, layer, pixUV);
    a *= tex2D(_FurMask, i.uv).r;      // 区域遮罩：黑 = 该处没有毛
    a *= lerp(0.7, 1.0, edgeW);        // 正面略微压稀（别压成雾）
    // 根部层做「实」、外层逐渐「散」：没有这个权重，12 层全是半透明 = 一片雾
    a *= lerp(0.9, 0.45, smoothstep(0.35, 1.0, layer));
    a *= saturate(_FurOpacity);
    a = pow(saturate(a), 0.8);         // 抬中间值，绒面才显得有厚度
    clip(a - 0.01);

    float3 L = normalize(_WorldSpaceLightPos0.xyz);

    // 毛发用 wrap lighting，比硬卡通分界柔和
    float wrap = saturate(dot(N, L) * 0.5 + 0.5);
    float atten = UNITY_SHADOW_ATTENUATION(i, i.wPos);
    float3 lightCol = _LightColor0.rgb * atten;
    float3 amb = UNITY_LIGHTMODEL_AMBIENT.rgb * _AmbientPower;

    float3 col = lerp(_FurColor.rgb, _FurTipColor.rgb, saturate(layer));

    // 跟随织物底色：默认让毛受 MainTex 染色，彩色印花上就不会白成一坨
    float3 albedo = tex2D(_MainTex, i.uv).rgb * _Color.rgb;
    col *= lerp(float3(1.0, 1.0, 1.0), albedo, saturate(_FurUseAlbedo));

    col *= amb + lightCol * lerp(1.0, wrap, saturate(_FurShade));
    // 毛根压暗，模拟绒面自身的遮蔽
    col *= lerp(1.0 - saturate(_FurRootDark), 1.0, saturate(layer));

    // 背光透射：毛尖在逆光下发亮
    float back = pow(saturate(dot(-L, V)), 3.0) * saturate(layer);
    col += _FurTipColor.rgb * lightCol * back * _FurSheen;

    UNITY_APPLY_FOG(i.fogCoord, col);
    return float4(col, saturate(a));
}
#endif

// ---------------------------------------------------------------- 阴影
struct v2fShadow
{
    V2F_SHADOW_CASTER;
    float2 uv : TEXCOORD1;
};

v2fShadow vertShadow(appdata_t v)
{
    v2fShadow o;
    UNITY_INITIALIZE_OUTPUT(v2fShadow, o);
    o.uv = TRANSFORM_TEX(v.texcoord, _MainTex);
    TRANSFER_SHADOW_CASTER_NORMALOFFSET(o)
    return o;
}

float4 fragShadow(v2fShadow i) : SV_Target
{
    float4 c = tex2D(_MainTex, i.uv) * _Color;
    float  mask = tex2D(_AlphaMask, i.uv).r;
    float  a = c.a * _Alpha * lerp(1.0, mask, _UseAlphaMask);
    PxAlphaClip(a);
    SHADOW_CASTER_FRAGMENT(i)
}

#endif // PLUSH_FX_COMMON
