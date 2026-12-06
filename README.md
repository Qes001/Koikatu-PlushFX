# PlushFX —— KK 毛绒 / 绒面着色器

给 **MaterialEditor** 用的毛绒着色器，两套机制叠着用：

- **壳层绒毛（shader 自己做）**：12 层半透明壳，做针织布边的细碎绒边、毛领的蓬松体积；
- **毛发片（插件生成真几何）**：`KK_PlushFX_FurGen.dll` 把源网格每个顶点扩成真正的毛片，做毛领那种「一根一根、能飘出轮廓」的长毛。

参数与三套配方见 [`参数说明.md`](参数说明.md)。

## 原理

### 壳层部分（PlushFX.shader）

1. 基础 Pass 正常绘制织物（卡通光照：`ShadeColor` / `ShadeShift` / `ShadeToony`）；
2. 再叠 **12 个绒毛 Pass**，每个 Pass 把整套网格沿顶点法线外扩 `FurLength × 层号/12`，并加一点重力下垂；
3. **轮廓加权**（`FurEdge`）：正对镜头的面几乎不外扩、也不长毛，越接近轮廓毛越长越密——真实绒毛就是只在布边冒出来；
4. 每层按**一根根的毛丝**剪裁：一个 UV 格子 = 一根毛，每根有自己的长度、粗细、根部偏移和存活判定，
   越往外层毛丝越细、越长不全（`FurLengthVar` 制造参差不齐的毛尖），因此不会出现"梳齿"或"千层饼"；
5. 毛色从 `FurColor`（根）渐变到 `FurTipColor`（尖），可选跟随 `MainTex` 底色（`FurUseAlbedo`），根部压暗、毛尖带背光透射。

不依赖任何贴图：纤维图案是 `Hash + ValueNoise` 程序化生成的；想要手绘毛流可以填 `FurMap`，想限制区域填 `FurMask`。

### 毛发片部分（PlushFX.FurGen 插件 + PlushFurFins.shader）

壳层的极限是「毡状绒面」——毛永远不会超出 `FurLength` 几毫米，也没有真正的丝状轮廓。
所以插件在运行时把源网格**每个顶点扩成 1~3 束毛片**（每束 4 顶点 / 2 三角形），再用 `PlushFurFins.shader` 画：

| 顶点属性 | 含义 |
| --- | --- |
| `uv2.x` | 毛丝绕法线的角度（0..1 → 0..2π），决定往哪边撇 |
| `uv2.y` | 0 = 毛根、1 = 毛尖 |
| `color.r` | 侧向符号 ±1（左右两边顶点） |
| `color.g` | 长度倍率（0.45~1.0，制造参差） |
| `color.b` | 粗细倍率（0.5~1.3） |

毛长、弯曲、颜色**仍然由 PlushFX 材质参数决定**（插件只是把参数白名单复制到毛片材质上），
所以在 MaterialEditor 里改参数是实时生效的，不需要插件重新生成网格。

## 安装

1. `KK_PlushFX.zipmod` → `Koikatu\mods\`
2. `KK_PlushFX_FurGen.dll` → `Koikatu\BepInEx\plugins\`
3. 进游戏 → MaterialEditor → 材质 Shader 选 **PlushFX** → 调 `Fur Length` 等参数
4. `Fur Cards`（`_FurFins`）保持默认 1：约 1 秒内插件会自动挂一个子渲染器画毛片；设 0 则移除

`PlushFurFins` 是插件专用着色器，**不要手动选**。

## 目录

```
008/
├─ manifest.xml                          ← zipmod 清单（MaterialEditor 靠它注册 shader 与参数）
├─ build.ps1                             ← 打包：插件 DLL + Unity 打 bundle + 生成 zipmod
├─ 参数说明.md
├─ abdata/chara/plushfx.unity3d          ← 打包产物（PlushFX + PlushFurFins 两个 shader）
├─ KK_PlushFX.zipmod                     ← zipmod 成品
├─ KK_PlushFX_FurGen.dll                 ← 插件成品（丢 BepInEx\plugins）
├─ Plugin/
│  ├─ FurGenPlugin.cs                    ← 插件源码（运行时生成毛片网格）
│  └─ PlushFX.FurGen.csproj              ← 可选：MSBuild / 在 VS、Rider 里打开
└─ UnityProject/
   ├─ Assets/Shaders/PlushFX.shader      ← 壳层绒毛着色器（12 层 + 阴影）
   ├─ Assets/Shaders/PlushFurFins.shader ← 毛发片着色器（插件专用）
   ├─ Assets/Shaders/FurCommon.cginc     ← 公共代码（噪声 / 光照 / 绒毛层）
   └─ Assets/Editor/BuildPlushFX.cs      ← 菜单 PlushFX → Build / Verify Shader Bundle
```

## 构建

```powershell
# Unity 5.6.2f1 打 bundle + 编译插件 DLL + 打 zipmod（默认找 E:\Unity\5.6.2f1\Editor\Unity.exe）
.\build.ps1
# 已经打过 bundle，只重编 DLL 和 zipmod
.\build.ps1 -SkipBundle
# 只重打 bundle + zipmod，不碰插件
.\build.ps1 -SkipPlugin
# 指定游戏目录（编译插件要 Koikatu_Data\Managed 与 BepInEx\core）
.\build.ps1 -GameRoot "D:\Game\Koikatu"
# 编译完直接部署：zipmod → mods\，DLL → BepInEx\plugins\
.\build.ps1 -Deploy
```

插件用 `%WINDIR%\Microsoft.NET\Framework*\v4.0.30319\csc.exe` 编译，并且 `/nostdlib` + 只引用游戏目录里的
2.0 版 `mscorlib` / `System`，这样 Unity 5.6 的 Mono 才绑得上（用 .NET 4 的 mscorlib 编出来会 `TypeLoadException`）。

校验打包结果（会真的把 bundle 加载一遍，列出两个 shader 和全部参数）：

```powershell
E:\Unity\5.6.2f1\Editor\Unity.exe -quit -batchmode -nographics `
  -projectPath .\UnityProject -executeMethod BuildPlushFX.Verify `
  -logFile .\unity_verify.log
```

## 当前状态

- 已在 Unity 5.6.2f1 编译通过，`BuildPlushFX.Verify` 确认 bundle 内两个 shader 均 `supported=True`、参数齐全；
- 产物：`abdata/chara/plushfx.unity3d`、`KK_PlushFX.zipmod`、`KK_PlushFX_FurGen.dll`；
- 毛丝密度默认 `FurStrandTiling = 1500`（上限 2000），`FurRootDark` 默认 0.15，四个颜色参数（`Color`/`ShadeColor`/`FurColor`/`FurTipColor`）默认全白 `#FFFFFFFF`。高密度下做了两级处理：
  **亚像素收敛**（一根毛不足一像素时把半径抬到半个像素，细丝融成绒面而不是漏成噪点雾）
  和**逐层 UV 错开**（12 层不再重叠成一根根"柱子"），配合"根部层实、外层散"的不透明度权重；
- 插件按 1 秒节流扫描场景，只处理 `shader == PlushFX && _FurFins >= 0.5` 的渲染器，
  按 `Renderer.GetInstanceID()` 缓存，网格/参数变化才重建，关掉即销毁；源网格顶点数上限 30000；
- **Unity 5.6 是 16 位索引**（没有 `Mesh.indexFormat`），所以毛片网格被限制在 60000 顶点内：
  先降「每顶点束数」(3→1)，还超就对源顶点隔点采样；
- 未做 KKS（2019.4 LTS）版本，需要时复制一份工程改 ProjectVersion 即可。

## 许可

与 FlowFX 保持一致：GPL-3.0。
