using System.IO;
using UnityEditor;
using UnityEngine;

/// <summary>
/// 把 Assets/Shaders/PlushFX.shader 打成 KK 的 shader 资源包：
///   E:\Dowond\008\abdata\chara\plushfx.unity3d
///
/// 菜单：PlushFX/Build Shader Bundle
/// 命令行：Unity.exe -quit -batchmode -projectPath &lt;本工程&gt; -executeMethod BuildPlushFX.Build
///
/// 打包前会把 PlushFX 加进 Project Settings → Graphics → Always Included Shaders，
/// 避免 shader 变体被裁剪导致进游戏后材质变粉 / 报 not supported。
/// </summary>
public static class BuildPlushFX
{
    const string ShaderPath = "Assets/Shaders/PlushFX.shader";
    const string FinShaderPath = "Assets/Shaders/PlushFurFins.shader";
    const string BundleName = "shaders/plushfx.unity3d";
    const string OutputFile = "abdata/chara/plushfx.unity3d";

    [MenuItem("PlushFX/Build Shader Bundle")]
    public static void Build()
    {
        Shader shader = AssetDatabase.LoadAssetAtPath<Shader>(ShaderPath);
        if (shader == null)
        {
            Debug.LogError("[PlushFX] 找不到或无法加载 " + ShaderPath);
            return;
        }

        Shader finShader = AssetDatabase.LoadAssetAtPath<Shader>(FinShaderPath);
        if (finShader == null)
        {
            Debug.LogError("[PlushFX] 找不到或无法加载 " + FinShaderPath);
            return;
        }

        EnsureAlwaysIncluded(shader);
        EnsureAlwaysIncluded(finShader);

        // 工程根目录 = UnityProject 的上一级
        // .NET 3.5 没有 Path.Combine(a, b, c)，只能两层嵌套
        string projRoot = Path.GetFullPath(Path.Combine(Path.Combine(Application.dataPath, ".."), ".."));
        string tempDir = Path.GetFullPath(Path.Combine(Path.Combine(projRoot, "UnityProject"), "Build"));
        if (Directory.Exists(tempDir)) Directory.Delete(tempDir, true);
        Directory.CreateDirectory(tempDir);

        AssetBundleBuild[] builds = new AssetBundleBuild[1];
        builds[0].assetBundleName = BundleName;
        builds[0].assetNames = new[] { ShaderPath, FinShaderPath };

        BuildPipeline.BuildAssetBundles(tempDir, builds, BuildAssetBundleOptions.None,
            BuildTarget.StandaloneWindows64);

        string produced = Path.Combine(Path.Combine(tempDir, "shaders"), "plushfx.unity3d");
        if (!File.Exists(produced))
        {
            Debug.LogError("[PlushFX] 打包失败，找不到 " + produced);
            return;
        }

        string target = Path.Combine(projRoot, OutputFile);
        Directory.CreateDirectory(Path.GetDirectoryName(target));
        if (File.Exists(target)) File.Delete(target);
        File.Copy(produced, target);

        Debug.Log("[PlushFX] 输出完成: " + target + " (" + new FileInfo(target).Length + " bytes)");
        AssetDatabase.Refresh();
    }

    /// <summary>
    /// 校验打出来的 bundle：真的把它加载一遍，列出里面的 shader 及其参数。
    /// 命令行：Unity.exe -quit -batchmode -projectPath &lt;本工程&gt; -executeMethod BuildPlushFX.Verify
    /// 用来确认 PlushFurFins 确实进了包（插件在运行时靠 Shader.Find("PlushFurFins") 取它）。
    /// </summary>
    [MenuItem("PlushFX/Verify Shader Bundle")]
    public static void Verify()
    {
        string projRoot = Path.GetFullPath(Path.Combine(Path.Combine(Application.dataPath, ".."), ".."));
        string bundlePath = Path.Combine(projRoot, OutputFile);
        if (!File.Exists(bundlePath))
        {
            Debug.LogError("[PlushFX][Verify] 找不到 " + bundlePath);
            return;
        }

        AssetBundle ab = AssetBundle.LoadFromFile(bundlePath);
        if (ab == null)
        {
            Debug.LogError("[PlushFX][Verify] 加载失败 " + bundlePath);
            return;
        }

        try
        {
            string[] names = ab.GetAllAssetNames();
            Debug.Log("[PlushFX][Verify] 资源数 " + names.Length + "，bundle " + new FileInfo(bundlePath).Length + " bytes");

            for (int i = 0; i < names.Length; i++)
            {
                Shader sh = ab.LoadAsset<Shader>(names[i]);
                if (sh == null)
                {
                    Debug.Log("[PlushFX][Verify]   " + names[i] + " (不是 shader)");
                    continue;
                }

                Debug.Log("[PlushFX][Verify]   shader = " + sh.name + " (supported=" + sh.isSupported + ")");

                // 新建材质读默认值：确认 bundle 里的默认值（例如毛丝密度）是对的
                Material probe = new Material(sh);
                int count = ShaderUtil.GetPropertyCount(sh);
                for (int p = 0; p < count; p++)
                {
                    string pname = ShaderUtil.GetPropertyName(sh, p);
                    string info = "";
                    ShaderUtil.ShaderPropertyType pt = ShaderUtil.GetPropertyType(sh, p);
                    if (pt == ShaderUtil.ShaderPropertyType.Float || pt == ShaderUtil.ShaderPropertyType.Range)
                    {
                        info = " = " + probe.GetFloat(pname);
                    }
                    else if (pt == ShaderUtil.ShaderPropertyType.Color)
                    {
                        Color c = probe.GetColor(pname);
                        info = " = " + c.r + "," + c.g + "," + c.b + "," + c.a;
                    }
                    Debug.Log("[PlushFX][Verify]       " + pname + info);
                }
                Object.DestroyImmediate(probe);
            }
        }
        finally
        {
            ab.Unload(true);
        }
    }

    /// <summary>把 shader 加入 Graphics 设置的 Always Included Shaders（不存在才加）</summary>
    static void EnsureAlwaysIncluded(Shader shader)
    {
        Object[] settings = AssetDatabase.LoadAllAssetsAtPath("ProjectSettings/GraphicsSettings.asset");
        if (settings == null || settings.Length == 0)
        {
            Debug.LogWarning("[PlushFX] 读不到 GraphicsSettings.asset，跳过 Always Included Shaders 处理");
            return;
        }

        SerializedObject so = new SerializedObject(settings[0]);
        SerializedProperty list = so.FindProperty("m_AlwaysIncludedShaders");
        if (list == null)
        {
            Debug.LogWarning("[PlushFX] GraphicsSettings 里没有 m_AlwaysIncludedShaders，跳过");
            return;
        }

        for (int i = 0; i < list.arraySize; i++)
        {
            if (list.GetArrayElementAtIndex(i).objectReferenceValue == shader) return;
        }

        list.InsertArrayElementAtIndex(list.arraySize);
        list.GetArrayElementAtIndex(list.arraySize - 1).objectReferenceValue = shader;
        so.ApplyModifiedProperties();
        AssetDatabase.SaveAssets();
        Debug.Log("[PlushFX] 已把 PlushFX 加入 Always Included Shaders");
    }
}
