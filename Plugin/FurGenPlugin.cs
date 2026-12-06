// PlushFX.FurGen —— 给 PlushFX 材质生成真实毛发几何的辅助插件
//
// 为什么需要插件：
//   shader 只能改像素，壳层绒毛（12 层）最多做到「毡状绒面」；
//   想要毛领那种「一根根长毛」，必须有真正的面片几何。
//   插件在运行时把源网格的每个顶点扩成 4 个顶点的毛片（hair card），
//   毛长/弯曲/颜色全部由 PlushFX 的材质参数在顶点着色器里控制，
//   所以你在 MaterialEditor 里调参数，插件不需要重新生成网格。
//
// 用法：
//   1) 装好 KK_PlushFX.zipmod 与 KK_PlushFX_FurGen.dll
//   2) 材质 Shader 选 PlushFX，把 Fur Cards 保持默认 1
//   3) 1 秒内插件会自动挂上一个子 SkinnedMeshRenderer 画毛发片
//   4) 不想要毛发片：Fur Cards = 0，插件会把生成的子对象移除

using System;
using System.Collections.Generic;
using BepInEx;
using UnityEngine;
using UnityEngine.Rendering;

namespace PlushFX.FurGen
{
    [BepInPlugin(Guid, "PlushFX Fur Generator", "1.0.0")]
    public class FurGenPlugin : BaseUnityPlugin
    {
        public const string Guid = "muse.plushfx.furgen";

        const string FinsObjectName = "PlushFX_Fins";
        const string SourceShader = "PlushFX";
        const string FinShader = "PlushFurFins";
        const float ScanInterval = 1.0f;
        const int MaxSourceVertices = 30000;
        // Unity 5.6 用 16 位索引，单个 mesh 必须少于 65535 个顶点（没有 indexFormat）
        const int MaxFinVertices = 60000;

        static readonly string[] FloatProps = new string[]
        {
            "_Alpha", "_Cutoff", "_UseCutoff", "_UseAlphaMask", "_CullMode", "_AmbientPower",
            "_FurLength", "_FurOpacity", "_FurRootDark", "_FurSheen", "_FurGravity",
            "_FurUseAlbedo", "_FurFinWidth"
        };

        static readonly string[] ColorProps = new string[]
        {
            "_Color", "_ShadeColor", "_FurColor", "_FurTipColor"
        };

        static readonly string[] TexProps = new string[]
        {
            "_MainTex", "_AlphaMask", "_FurMask"
        };

        class Entry
        {
            public GameObject go;
            public Mesh mesh;
            public Material mat;
            public int sourceMeshId;
            public float fins;
            public int strandsPerVertex;
        }

        readonly Dictionary<int, Entry> entries = new Dictionary<int, Entry>();
        float timer;
        Shader cachedFinShader;

        void Awake()
        {
            Logger.LogInfo("[PlushFX-FurGen] 已启动，等待 PlushFX 材质…");
        }

        void OnDestroy()
        {
            ClearAll();
        }

        void Update()
        {
            timer += Time.unscaledDeltaTime;
            if (timer < ScanInterval) return;
            timer = 0f;

            try { Refresh(); }
            catch (Exception e) { Logger.LogWarning("[PlushFX-FurGen] 扫描出错: " + e.Message); }
        }

        void Refresh()
        {
            Renderer[] renderers = FindObjectsOfType<Renderer>();
            HashSet<int> alive = new HashSet<int>();

            for (int i = 0; i < renderers.Length; i++)
            {
                Renderer r = renderers[i];
                if (r == null || r.gameObject == null) continue;
                if (r.gameObject.name == FinsObjectName) continue;

                Material m = r.sharedMaterial;
                if (m == null || m.shader == null || m.shader.name != SourceShader) continue;

                float fins = m.HasProperty("_FurFins") ? m.GetFloat("_FurFins") : 0f;
                if (fins < 0.5f) continue;

                Mesh src = GetSourceMesh(r);
                if (src == null || src.vertexCount == 0 || src.vertexCount > MaxSourceVertices) continue;

                int id = r.GetInstanceID();
                int perVertex = Mathf.Clamp(Mathf.RoundToInt(fins), 1, 3);
                alive.Add(id);

                Entry e;
                if (entries.TryGetValue(id, out e) && e.go != null)
                {
                    if (e.sourceMeshId == src.GetInstanceID()
                        && e.strandsPerVertex == perVertex
                        && Mathf.Abs(e.fins - fins) < 0.01f)
                    {
                        CopyParams(m, e.mat);
                        continue;
                    }
                    DestroyEntry(id);
                }

                Entry built = Build(r, src, m, fins, perVertex);
                if (built != null) entries[id] = built;
            }

            // 清理已消失 / 已关闭的
            List<int> dead = null;
            foreach (KeyValuePair<int, Entry> kv in entries)
            {
                if (!alive.Contains(kv.Key))
                {
                    if (dead == null) dead = new List<int>();
                    dead.Add(kv.Key);
                }
            }
            if (dead != null)
            {
                for (int i = 0; i < dead.Count; i++) DestroyEntry(dead[i]);
            }
        }

        static Mesh GetSourceMesh(Renderer r)
        {
            SkinnedMeshRenderer smr = r as SkinnedMeshRenderer;
            if (smr != null) return smr.sharedMesh;

            MeshFilter mf = r.GetComponent<MeshFilter>();
            return mf != null ? mf.sharedMesh : null;
        }

        Entry Build(Renderer r, Mesh src, Material srcMat, float fins, int perVertex)
        {
            if (cachedFinShader == null) cachedFinShader = Shader.Find(FinShader);
            if (cachedFinShader == null)
            {
                Logger.LogWarning("[PlushFX-FurGen] 找不到着色器 " + FinShader + "，材质是否用的 PlushFX？");
                return null;
            }

            Mesh mesh = BuildFinMesh(src, perVertex);
            if (mesh == null) return null;

            GameObject go = new GameObject(FinsObjectName);
            go.transform.SetParent(r.transform, false);
            go.hideFlags = HideFlags.DontSave;

            Material mat = new Material(cachedFinShader);
            mat.hideFlags = HideFlags.DontSave;
            CopyParams(srcMat, mat);

            float len = srcMat.HasProperty("_FurLength") ? srcMat.GetFloat("_FurLength") : 0.01f;

            SkinnedMeshRenderer srcSmr = r as SkinnedMeshRenderer;
            if (srcSmr != null)
            {
                SkinnedMeshRenderer ns = go.AddComponent<SkinnedMeshRenderer>();
                ns.sharedMesh = mesh;
                ns.bones = srcSmr.bones;
                ns.rootBone = srcSmr.rootBone;
                ns.sharedMaterial = mat;
                ns.updateWhenOffscreen = true;
                Bounds b = srcSmr.localBounds;
                b.Expand(len * 3f + 0.02f);
                ns.localBounds = b;
                ns.shadowCastingMode = ShadowCastingMode.Off;
                ns.receiveShadows = false;
            }
            else
            {
                MeshFilter mf = go.AddComponent<MeshFilter>();
                mf.sharedMesh = mesh;
                MeshRenderer mr = go.AddComponent<MeshRenderer>();
                mr.sharedMaterial = mat;
                mr.shadowCastingMode = ShadowCastingMode.Off;
                mr.receiveShadows = false;
            }

            Entry e = new Entry();
            e.go = go;
            e.mesh = mesh;
            e.mat = mat;
            e.sourceMeshId = src.GetInstanceID();
            e.fins = fins;
            e.strandsPerVertex = perVertex;
            return e;
        }

        // 每个源顶点 -> perVertex 束毛，每束 4 顶点（根左/根右/尖左/尖右）
        // 顶点属性约定见 PlushFurFins.shader
        static Mesh BuildFinMesh(Mesh src, int perVertex)
        {
            Vector3[] v = src.vertices;
            Vector3[] n = src.normals;
            Vector2[] uv = src.uv;
            BoneWeight[] bw = src.boneWeights;

            int count = v.Length;
            if (n == null || n.Length != count)
            {
                n = new Vector3[count];
                for (int i = 0; i < count; i++) n[i] = Vector3.up;
            }
            if (uv == null || uv.Length != count)
            {
                uv = new Vector2[count];
            }

            bool hasBones = bw != null && bw.Length == count;

            // 顶点预算：strands * 4 必须压到 16 位索引能容纳的范围
            // 先减每顶点束数，再对源顶点隔点采样（毛会稀疏一点，但不会爆网格上限）
            int stride = 1;
            while (count / stride * perVertex * 4 > MaxFinVertices)
            {
                if (perVertex > 1) perVertex--;
                else stride++;
            }

            int used = (count + stride - 1) / stride;
            int strands = used * perVertex;

            Vector3[] nv = new Vector3[strands * 4];
            Vector3[] nn = new Vector3[strands * 4];
            Vector2[] nuv = new Vector2[strands * 4];
            Vector2[] nuv2 = new Vector2[strands * 4];
            Color[] nc = new Color[strands * 4];
            BoneWeight[] nb = hasBones ? new BoneWeight[strands * 4] : null;
            int[] tris = new int[strands * 6];

            int s = 0;
            for (int i = 0; i < count; i += stride)
            {
                for (int k = 0; k < perVertex; k++)
                {
                    float rAng  = Hash(i * 31 + k * 977);
                    float rLen  = Hash(i * 71 + k * 131 + 7);
                    float rRad  = Hash(i * 137 + k * 53 + 19);

                    int b = s * 4;
                    for (int c = 0; c < 4; c++)
                    {
                        nv[b + c]   = v[i];
                        nn[b + c]   = n[i];
                        nuv[b + c]  = uv[i];
                        nuv2[b + c] = new Vector2(rAng, (c >= 2) ? 1f : 0f);

                        float side = (c == 0 || c == 2) ? -1f : 1f;
                        nc[b + c] = new Color(side, 0.45f + rLen * 0.55f, 0.5f + rRad * 0.8f, 1f);

                        if (hasBones) nb[b + c] = bw[i];
                    }

                    tris[s * 6 + 0] = b + 0;
                    tris[s * 6 + 1] = b + 2;
                    tris[s * 6 + 2] = b + 1;
                    tris[s * 6 + 3] = b + 1;
                    tris[s * 6 + 4] = b + 2;
                    tris[s * 6 + 5] = b + 3;
                    s++;
                }
            }

            Mesh mesh = new Mesh();
            mesh.name = "PlushFX_Fins";
            mesh.vertices = nv;
            mesh.normals = nn;
            mesh.uv = nuv;
            mesh.uv2 = nuv2;
            mesh.colors = nc;
            if (hasBones) mesh.boneWeights = nb;
            mesh.triangles = tris;
            mesh.RecalculateBounds();
            return mesh;
        }

        static void CopyParams(Material from, Material to)
        {
            if (from == null || to == null) return;

            for (int i = 0; i < FloatProps.Length; i++)
            {
                string p = FloatProps[i];
                if (from.HasProperty(p) && to.HasProperty(p)) to.SetFloat(p, from.GetFloat(p));
            }
            for (int i = 0; i < ColorProps.Length; i++)
            {
                string p = ColorProps[i];
                if (from.HasProperty(p) && to.HasProperty(p)) to.SetColor(p, from.GetColor(p));
            }
            for (int i = 0; i < TexProps.Length; i++)
            {
                string p = TexProps[i];
                if (from.HasProperty(p) && to.HasProperty(p)) to.SetTexture(p, from.GetTexture(p));
            }
        }

        static float Hash(int x)
        {
            unchecked
            {
                uint h = (uint)x;
                h ^= h >> 16;
                h *= 0x7feb352d;
                h ^= h >> 15;
                h *= 0x846ca68b;
                h ^= h >> 16;
                return (h & 0xFFFFFF) / 16777215f;
            }
        }

        void DestroyEntry(int id)
        {
            Entry e;
            if (!entries.TryGetValue(id, out e)) return;
            entries.Remove(id);

            if (e.go != null) Destroy(e.go);
            if (e.mesh != null) Destroy(e.mesh);
            if (e.mat != null) Destroy(e.mat);
        }

        void ClearAll()
        {
            List<int> ids = new List<int>(entries.Keys);
            for (int i = 0; i < ids.Count; i++) DestroyEntry(ids[i]);
            entries.Clear();
        }
    }
}
