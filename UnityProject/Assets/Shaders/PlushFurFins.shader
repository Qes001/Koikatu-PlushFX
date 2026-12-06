// ============================================================================
//  PlushFurFins —— 由 PlushFX.FurGen 插件生成的「毛发片」专用着色器
//
//  插件在运行时为 PlushFX 材质生成 4 顶点一束的毛片网格（不是壳层），
//  顶点数据约定：
//    TEXCOORD1.xy = (毛丝角度 0..1, 0=根部 1=尖端)
//    COLOR.rgba    = (侧向 -1/+1, 长度倍率, 粗细倍率, 1)
//  毛长、毛色、下垂等仍然由材质参数控制，插件只负责铺几何。
// ============================================================================
Shader "PlushFurFins"
{
    Properties
    {
        _MainTex ("Albedo", 2D) = "white" {}
        _Color ("Tint", Color) = (1,1,1,1)
        _Alpha ("Alpha", Range(0,2)) = 1
        _UseAlphaMask ("Use Alpha Mask", Range(0,1)) = 0
        _AlphaMask ("Alpha Mask (R)", 2D) = "white" {}
        _UseCutoff ("Use Alpha Cutoff", Range(0,1)) = 0
        _Cutoff ("Alpha Cutoff", Range(0,1)) = 0.5
        _CullMode ("Cull", Range(0,2)) = 0

        _ShadeColor ("Shade Color", Color) = (1,1,1,1)
        _AmbientPower ("Ambient Power", Range(0,2)) = 1

        _FurLength ("Fur Length (m)", Range(0,0.03)) = 0.01
        _FurFinWidth ("Fur Card Width (m)", Range(0,0.01)) = 0.0025
        _FurOpacity ("Fur Opacity", Range(0,1)) = 0.95
        _FurColor ("Fur Root Color", Color) = (1,1,1,1)
        _FurTipColor ("Fur Tip Color", Color) = (1,1,1,1)
        _FurUseAlbedo ("Fur Follows MainTex Color", Range(0,1)) = 0
        _FurRootDark ("Fur Root Darkening", Range(0,1)) = 0.15
        _FurSheen ("Fur Backlight Sheen", Range(0,4)) = 0.6
        _FurGravity ("Fur Droop", Range(0,2)) = 0.25
        _FurMask ("Fur Area Mask (R)", 2D) = "white" {}
    }

    SubShader
    {
        Tags
        {
            "Queue" = "Transparent"
            "RenderType" = "Transparent"
            "IgnoreProjector" = "True"
        }
        LOD 100

        Pass
        {
            Name "FINS"
            Tags { "LightMode" = "ForwardBase" }

            Blend SrcAlpha OneMinusSrcAlpha
            ZWrite On
            ZTest LEqual
            Cull [_CullMode]

            CGPROGRAM
            #pragma vertex vertFin
            #pragma fragment fragFin
            #pragma target 3.0
            #pragma multi_compile_fwdbase
            #pragma multi_compile_fog

            #include "UnityCG.cginc"
            #include "Lighting.cginc"
            #include "AutoLight.cginc"

            sampler2D _MainTex;
            float4 _MainTex_ST;
            float4 _Color;
            float _Alpha;
            float _UseAlphaMask;
            sampler2D _AlphaMask;
            float _UseCutoff;
            float _Cutoff;
            float4 _ShadeColor;
            float _AmbientPower;
            float _FurLength;
            float _FurFinWidth;
            float _FurOpacity;
            float4 _FurColor;
            float4 _FurTipColor;
            float _FurUseAlbedo;
            float _FurRootDark;
            float _FurSheen;
            float _FurGravity;
            sampler2D _FurMask;

            struct appdata_t
            {
                float4 vertex   : POSITION;
                float3 normal   : NORMAL;
                float2 uv       : TEXCOORD0;
                float2 uv2      : TEXCOORD1;
                float4 color    : COLOR;
            };

            struct v2f
            {
                float4 pos   : SV_POSITION;
                float2 uv    : TEXCOORD0;
                float3 wN    : TEXCOORD1;
                float3 wPos  : TEXCOORD2;
                float2 fuv   : TEXCOORD3;   // x = 侧向 -1..1, y = 高度 0..1
                float4 color : TEXCOORD4;   // 每根毛的随机数
                UNITY_SHADOW_COORDS(5)
                UNITY_FOG_COORDS(6)
            };

            v2f vertFin(appdata_t v)
            {
                v2f o;
                UNITY_INITIALIZE_OUTPUT(v2f, o);

                float3 n  = normalize(v.normal);
                float3 t1 = cross(n, float3(0.0, 1.0, 0.0));
                if (dot(t1, t1) < 0.001) t1 = cross(n, float3(1.0, 0.0, 0.0));
                t1 = normalize(t1);
                float3 t2 = cross(n, t1);

                float  ang  = v.uv2.x * 6.2831853;
                float3 flat = t1 * cos(ang) + t2 * sin(ang);
                float3 dir  = normalize(flat + n * 0.55);       // 略微立起来，别完全贴面
                float3 perp = normalize(cross(n, flat));        // 毛片宽度方向

                float  tip   = v.uv2.y;
                float  side  = v.color.r;
                float  lenS  = v.color.g;
                float  radS  = v.color.b;

                float3 downO = normalize(mul((float3x3)unity_WorldToObject, float3(0.0, -1.0, 0.0)));
                float  len   = _FurLength * lenS;
                float  halfW = _FurFinWidth * 0.5 * radS * lerp(1.0, 0.35, tip);

                float3 p = v.vertex.xyz
                         + dir   * (len * tip)
                         + perp  * (halfW * side)
                         + downO * (len * tip * tip * _FurGravity);

                o.pos   = UnityObjectToClipPos(float4(p, 1.0));
                o.uv    = TRANSFORM_TEX(v.uv, _MainTex);
                o.wN    = normalize(mul((float3x3)unity_ObjectToWorld, v.normal));
                o.wPos  = mul(unity_ObjectToWorld, float4(p, 1.0)).xyz;
                o.fuv   = float2(side, tip);
                o.color = v.color;

                UNITY_TRANSFER_SHADOW(o, v.uv);
                UNITY_TRANSFER_FOG(o, o.pos);
                return o;
            }

            float4 fragFin(v2f i) : SV_Target
            {
                // 横向收边：越靠两侧越透，形成细长毛丝而不是硬边条带
                float edge = 1.0 - smoothstep(0.45, 1.0, abs(i.fuv.x));
                float a = edge * saturate(_FurOpacity);
                a *= saturate(1.0 - i.fuv.y * i.fuv.y * 0.55);        // 尖端渐隐
                a *= tex2D(_FurMask, i.uv).r;
                clip(a - 0.25);

                float3 N = normalize(i.wN);
                float3 L = normalize(_WorldSpaceLightPos0.xyz);
                float3 V = normalize(_WorldSpaceCameraPos - i.wPos);

                float wrap = saturate(dot(N, L) * 0.5 + 0.5);
                float atten = UNITY_SHADOW_ATTENUATION(i, i.wPos);
                float3 lightCol = _LightColor0.rgb * atten;
                float3 amb = UNITY_LIGHTMODEL_AMBIENT.rgb * _AmbientPower;

                float3 col = lerp(_FurColor.rgb, _FurTipColor.rgb, saturate(i.fuv.y));
                float3 albedo = tex2D(_MainTex, i.uv).rgb * _Color.rgb;
                col *= lerp(float3(1.0, 1.0, 1.0), albedo, saturate(_FurUseAlbedo));

                col *= amb + lightCol * wrap;
                col *= lerp(1.0 - saturate(_FurRootDark), 1.0, saturate(i.fuv.y));

                float back = pow(saturate(dot(-L, V)), 3.0) * saturate(i.fuv.y);
                col += _FurTipColor.rgb * lightCol * back * _FurSheen;

                UNITY_APPLY_FOG(i.fogCoord, col);
                return float4(col, saturate(a));
            }
            ENDCG
        }
    }

    Fallback "Diffuse"
}
