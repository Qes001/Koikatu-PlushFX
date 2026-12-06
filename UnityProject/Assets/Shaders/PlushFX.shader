// ============================================================================
//  PlushFX —— KK / KKS 用「毛绒 / 绒面」着色器（MaterialEditor 专用）
//
//  效果：
//    1) 毛领 / 毛球 / 袖口那种茂盛长毛（默认参数即是这个观感）
//    2) 针织布边的细碎绒边（把 FurLength 调到 0.002~0.003、FurEdge 拉到 0.9）
//
//  做法：壳层绒毛（shell fur）+ 逐根毛丝
//    基础 Pass 正常绘制织物本身，然后 12 个 Pass 沿法线逐层外扩整套网格；
//    每个 Pass 用「一个 UV 格子 = 一根毛」的毛丝蒙版做半透明叠加，
//    每根毛有自己的长度 / 粗细 / 根部偏移，越往外越细、越长不全 → 松软绒面。
//
//  引擎：Unity 5.6.2f1（Koikatsu）。KKS(2019.4 LTS) 亦可编译。
//  依赖：无贴图依赖；FurMap 可选用于替换成手绘毛流。
// ============================================================================
Shader "PlushFX"
{
    Properties
    {
        // ---------------- 基础 ----------------
        _MainTex ("Albedo", 2D) = "white" {}
        _Color ("Tint", Color) = (1,1,1,1)
        _AlphaMask ("Alpha Mask (R)", 2D) = "white" {}
        _UseAlphaMask ("Use Alpha Mask", Range(0,1)) = 0
        _Alpha ("Alpha", Range(0,2)) = 1
        _UseCutoff ("Use Alpha Cutoff", Range(0,1)) = 0
        _Cutoff ("Alpha Cutoff", Range(0,1)) = 0.5
        _CullMode ("Cull (0=Off 1=Front 2=Back)", Range(0,2)) = 2
        _ZWriteMode ("ZWrite (0=Off 1=On)", Range(0,1)) = 1

        // ---------------- 卡通光照 ----------------
        _ShadeColor ("Shade Color", Color) = (1,1,1,1)
        _ShadeShift ("Shade Shift", Range(-1,1)) = 0
        _ShadeToony ("Shade Toony (1=Hard)", Range(0,1)) = 0.8
        _AmbientPower ("Ambient Power", Range(0,2)) = 1

        // ---------------- 毛绒 ----------------
        _FurLength ("Fur Length (m)", Range(0,0.03)) = 0.01
        _FurDensity ("Fur Density", Range(0,1)) = 0.95
        _FurEdge ("Fur Edge Focus (0=AllOver 1=Edges Only)", Range(0,1)) = 0.45
        _FurOpacity ("Fur Opacity", Range(0,1)) = 0.95
        _FurColor ("Fur Root Color", Color) = (1,1,1,1)
        _FurTipColor ("Fur Tip Color", Color) = (1,1,1,1)
        _FurUseAlbedo ("Fur Follows MainTex Color", Range(0,1)) = 0
        _FurStrandTiling ("Fur Strand Density", Range(1,2000)) = 1500
        _FurStrandWidth ("Fur Strand Width", Range(0.05,1)) = 0.8
        _FurStrandJitter ("Fur Strand Randomness", Range(0,1)) = 0.5
        _FurLengthVar ("Fur Length Variation", Range(0,1)) = 0.45
        _FurFlow ("Fur Lean (Comb Direction)", Range(0,1)) = 0.2
        _FurFlowAngle ("Fur Lean Direction (deg)", Range(-1,360)) = 270
        _FurGravity ("Fur Droop", Range(0,2)) = 0.25
        _FurShade ("Fur Shading (0=Flat)", Range(0,1)) = 0.9
        _FurSheen ("Fur Backlight Sheen", Range(0,4)) = 0.6
        _FurRootDark ("Fur Root Darkening", Range(0,1)) = 0.15
        _FurMap ("Fur Fiber Map (R, Optional)", 2D) = "white" {}
        _FurUseMap ("Use Fur Fiber Map", Range(0,1)) = 0
        _FurMask ("Fur Area Mask (R)", 2D) = "white" {}
        _FurFins ("Fur Cards (Needs FurGen Plugin, 0=Off)", Range(0,3)) = 1
        _FurFinWidth ("Fur Card Width (m)", Range(0,0.01)) = 0.0025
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

        // ====================================================================
        // 基础：织物本体 + 卡通光照
        // ====================================================================
        Pass
        {
            Name "FORWARD"
            Tags { "LightMode" = "ForwardBase" }

            Blend SrcAlpha OneMinusSrcAlpha
            ZWrite [_ZWriteMode]
            Cull [_CullMode]

            CGPROGRAM
            #pragma vertex vertBase
            #pragma fragment fragBase
            #pragma target 3.0
            #pragma multi_compile_fwdbase
            #pragma multi_compile_fog

            #include "UnityCG.cginc"
            #include "FurCommon.cginc"
            ENDCG
        }

        // ====================================================================
        // 绒毛壳层 1/12 ~ 12/12
        //   半透明叠加（不写深度）：少层数也能堆出松软的体积感
        //   每层只改一个常量，其余逻辑共用 FurCommon.cginc
        // ====================================================================
        Pass
        {
            Name "FUR01"
            Blend SrcAlpha OneMinusSrcAlpha
            ZWrite Off
            ZTest LEqual
            Cull [_CullMode]

            CGPROGRAM
            #pragma vertex vertFur
            #pragma fragment fragFur
            #pragma target 3.0
            #pragma multi_compile_fwdbase
            #pragma multi_compile_fog
            #define FUR_LAYER 0.0833

            #include "UnityCG.cginc"
            #include "FurCommon.cginc"
            ENDCG
        }

        Pass
        {
            Name "FUR02"
            Blend SrcAlpha OneMinusSrcAlpha
            ZWrite Off
            ZTest LEqual
            Cull [_CullMode]

            CGPROGRAM
            #pragma vertex vertFur
            #pragma fragment fragFur
            #pragma target 3.0
            #pragma multi_compile_fwdbase
            #pragma multi_compile_fog
            #define FUR_LAYER 0.1667

            #include "UnityCG.cginc"
            #include "FurCommon.cginc"
            ENDCG
        }

        Pass
        {
            Name "FUR03"
            Blend SrcAlpha OneMinusSrcAlpha
            ZWrite Off
            ZTest LEqual
            Cull [_CullMode]

            CGPROGRAM
            #pragma vertex vertFur
            #pragma fragment fragFur
            #pragma target 3.0
            #pragma multi_compile_fwdbase
            #pragma multi_compile_fog
            #define FUR_LAYER 0.25

            #include "UnityCG.cginc"
            #include "FurCommon.cginc"
            ENDCG
        }

        Pass
        {
            Name "FUR04"
            Blend SrcAlpha OneMinusSrcAlpha
            ZWrite Off
            ZTest LEqual
            Cull [_CullMode]

            CGPROGRAM
            #pragma vertex vertFur
            #pragma fragment fragFur
            #pragma target 3.0
            #pragma multi_compile_fwdbase
            #pragma multi_compile_fog
            #define FUR_LAYER 0.3333

            #include "UnityCG.cginc"
            #include "FurCommon.cginc"
            ENDCG
        }

        Pass
        {
            Name "FUR05"
            Blend SrcAlpha OneMinusSrcAlpha
            ZWrite Off
            ZTest LEqual
            Cull [_CullMode]

            CGPROGRAM
            #pragma vertex vertFur
            #pragma fragment fragFur
            #pragma target 3.0
            #pragma multi_compile_fwdbase
            #pragma multi_compile_fog
            #define FUR_LAYER 0.4167

            #include "UnityCG.cginc"
            #include "FurCommon.cginc"
            ENDCG
        }

        Pass
        {
            Name "FUR06"
            Blend SrcAlpha OneMinusSrcAlpha
            ZWrite Off
            ZTest LEqual
            Cull [_CullMode]

            CGPROGRAM
            #pragma vertex vertFur
            #pragma fragment fragFur
            #pragma target 3.0
            #pragma multi_compile_fwdbase
            #pragma multi_compile_fog
            #define FUR_LAYER 0.5

            #include "UnityCG.cginc"
            #include "FurCommon.cginc"
            ENDCG
        }

        Pass
        {
            Name "FUR07"
            Blend SrcAlpha OneMinusSrcAlpha
            ZWrite Off
            ZTest LEqual
            Cull [_CullMode]

            CGPROGRAM
            #pragma vertex vertFur
            #pragma fragment fragFur
            #pragma target 3.0
            #pragma multi_compile_fwdbase
            #pragma multi_compile_fog
            #define FUR_LAYER 0.5833

            #include "UnityCG.cginc"
            #include "FurCommon.cginc"
            ENDCG
        }

        Pass
        {
            Name "FUR08"
            Blend SrcAlpha OneMinusSrcAlpha
            ZWrite Off
            ZTest LEqual
            Cull [_CullMode]

            CGPROGRAM
            #pragma vertex vertFur
            #pragma fragment fragFur
            #pragma target 3.0
            #pragma multi_compile_fwdbase
            #pragma multi_compile_fog
            #define FUR_LAYER 0.6667

            #include "UnityCG.cginc"
            #include "FurCommon.cginc"
            ENDCG
        }

        Pass
        {
            Name "FUR09"
            Blend SrcAlpha OneMinusSrcAlpha
            ZWrite Off
            ZTest LEqual
            Cull [_CullMode]

            CGPROGRAM
            #pragma vertex vertFur
            #pragma fragment fragFur
            #pragma target 3.0
            #pragma multi_compile_fwdbase
            #pragma multi_compile_fog
            #define FUR_LAYER 0.75

            #include "UnityCG.cginc"
            #include "FurCommon.cginc"
            ENDCG
        }

        Pass
        {
            Name "FUR10"
            Blend SrcAlpha OneMinusSrcAlpha
            ZWrite Off
            ZTest LEqual
            Cull [_CullMode]

            CGPROGRAM
            #pragma vertex vertFur
            #pragma fragment fragFur
            #pragma target 3.0
            #pragma multi_compile_fwdbase
            #pragma multi_compile_fog
            #define FUR_LAYER 0.8333

            #include "UnityCG.cginc"
            #include "FurCommon.cginc"
            ENDCG
        }

        Pass
        {
            Name "FUR11"
            Blend SrcAlpha OneMinusSrcAlpha
            ZWrite Off
            ZTest LEqual
            Cull [_CullMode]

            CGPROGRAM
            #pragma vertex vertFur
            #pragma fragment fragFur
            #pragma target 3.0
            #pragma multi_compile_fwdbase
            #pragma multi_compile_fog
            #define FUR_LAYER 0.9167

            #include "UnityCG.cginc"
            #include "FurCommon.cginc"
            ENDCG
        }

        Pass
        {
            Name "FUR12"
            Blend SrcAlpha OneMinusSrcAlpha
            ZWrite Off
            ZTest LEqual
            Cull [_CullMode]

            CGPROGRAM
            #pragma vertex vertFur
            #pragma fragment fragFur
            #pragma target 3.0
            #pragma multi_compile_fwdbase
            #pragma multi_compile_fog
            #define FUR_LAYER 1.0

            #include "UnityCG.cginc"
            #include "FurCommon.cginc"
            ENDCG
        }

        // ====================================================================
        // 阴影投射（只画基础层，绒毛不投影，避免阴影糊成一团）
        // ====================================================================
        Pass
        {
            Name "SHADOWCASTER"
            Tags { "LightMode" = "ShadowCaster" }

            ZWrite On
            ZTest LEqual
            Cull [_CullMode]

            CGPROGRAM
            #pragma vertex vertShadow
            #pragma fragment fragShadow
            #pragma target 3.0
            #pragma multi_compile_shadowcaster

            #include "UnityCG.cginc"
            #include "FurCommon.cginc"
            ENDCG
        }
    }

    Fallback "Diffuse"
}
