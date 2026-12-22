# 青溪河谷 · 场景源文件

在 Blender 4.0.2 打开 Qingxi.blend。工程中存放河谷地形、两种针叶树网格、蕨类、草和卵石原型。植被的批量摆放、水面反射、风与材质混合在 Godot 内运行。场景单位为米。

在本目录运行以下命令可从保留的 CC0 网格重建，输出 valley/assets 下的四个 GLB 与 valley/grove.json。Godot 工程中的图像可继续沿用。本命令会重存当前目录的 Qingxi.blend。

```bash
blender -b -t 1 --factory-startup --python-exit-code 1 -P wild.py
```

原始资源的下载链接和内容摘要记录在 sources.json。采用 Poly Haven 的 CC0 资产 https://polyhaven.com/license ，几何原型为 Fern 02、Grass Medium 01、Rock 07。游戏用针叶贴图取自 Fir Tree 01，树干和枝条由脚本布置。未包含实地测绘数据。

sedge.blend 包含带 UV 的 83 叶细草原型。运行 `blender -b -t 1 --factory-startup --python-exit-code 1 -P tuft.py` 可重建 sedge.glb。羽状蕨叶、林地草、细草分别使用不同的风动参数。
