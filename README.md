# 游戏

《山河剑行》是国风武侠角色扮演游戏。这里是 **Godot 4.7.2 的 v0.10.0 青溪河谷 PC 预览版**。可在村庄探索、交谈、触发机缘、战斗，也能在独立河谷里步行看景。

![青溪河谷浅滩，运行导出包后截取的游戏画面](docs/valley/valley1.png)

[河岸](docs/valley/valley0.png) · [远山](docs/valley/valley2.png) · [林下](docs/valley/valley3.png)

## 从源码运行

用 Godot 4.7.2 打开根目录的 `project.godot`，等待资源导入后按 F5。也可以在项目根目录执行以下命令。

```sh
godot --headless --import
godot --path .
```

首次运行需要生成本机导入缓存。单机无需启动 Rust 服务。若设备不支持 Forward+，可用 `godot --path . --rendering-method gl_compatibility` 启动。

| 场景 | 操作 |
| --- | --- |
| 单机自由活动 | WASD 移动，E 或 Enter 交谈，J 或空格攻击，Q 或 Shift 轻功，F 剑意 |
| 村庄视角与环境 | V 切换俯视和越肩，F6 切换季节，F7 更换本地布景种子 |
| 进入河谷 | 在单机自由活动时按 F8。对话、战斗、打开菜单或联机期间入口关闭 |
| 河谷步行 | WASD 行走，Shift 加速，按住鼠标右键转头 |
| 河谷取景 | 数字 1 至 4 依次查看河岸、浅滩、远山和林下。按 0 或移动键回到步行机位 |
| 返回村庄 | 按 Esc 或 F8 返回，恢复原地图位置和时钟状态 |

## 版本范围

河谷是单独的步行区域，地形由 Blender 程序建模，采用分块植被、草叶风动和水面反射。河谷尚无任务、联机、游泳或四季同步。原地图仍保留 HD-2D 风格。主角使用 27 骨蒙皮和程序驱动的剑招，目前没有完整动捕和面部表情系统。

本分支保留 v0.9.9 的 Rust 游客联机功能，支持青溪村双人互见、聊天、组队与木人合练。仅供本机或可信局域网验证，未实现公网账户鉴权和 WSS。单机存档与联机进度分开。要在本机联测，可在安装 Rust 工具链后执行以下命令。

```sh
cd server_rust
cargo run --locked --release --features online --bin shanhe_online
```

在两个客户端点右上角「盟」，使用不同昵称连接默认地址 `ws://localhost:7892`。请勿将游客服务暴露到公网。

## 导出和复测

安装对应版本的 Godot 导出模板后，在项目根目录运行以下命令。生成的 PCK 需配合 Godot 4.7.2 使用。

```sh
godot --headless --export-pack Linux "$PWD/shanhe_valley_v0.10.0.pck"
godot --main-pack shanhe_valley_v0.10.0.pck
```

下列命令复测工程与联机。最后一项需要 Rust 工具链和上一步的 PCK。

```sh
python3 check_godot_project.py .
godot --headless --import
godot --headless --script res://tests/compile_shaders.gd
godot --headless --script res://tests/check_3d_scene.gd
godot --headless --script res://tests/run_tests_hd2d.gd
godot --headless --fixed-fps 60 --quit-after 60 res://scenes/main.tscn
godot --headless --fixed-fps 60 --script res://tests/test_river.gd
python3 tests/check_online.py --godot godot --pck "$PWD/shanhe_valley_v0.10.0.pck"
```

## 实测结果和局限

- **Linux 逻辑测试**通过 300 项基础回归和 10 项河谷检查。v0.10.0 原版已通过源码、PCK 双客户端联测。本分支修正了干净检出后首次导入的字体加载顺序，并在无缓存副本上复测了基础回归与河谷检查。
- **PC 画面**见页首。截图来自导出包的 GL Compatibility 窗口，使用 Mesa llvmpipe 软件渲染。尚未在独立显卡上验证 Forward+、1080p 60 帧或显存占用。
- **Android 场景实测**使用 Godot 4.7.2、Adreno 750 和 Vulkan Mobile，在隐藏虚拟屏单独加载 `valley/river.tscn`。1280×720 下，浅滩固定机位限帧 30，连续 6.242 秒绘制 64 帧，平均约 **10.3 帧/秒**。这是一次短测，流畅度仍需优化。未验证 Android 整包、触控或音频。

[手机河岸](docs/valley/mobile0.png) · [手机浅滩](docs/valley/mobile1.png) · [手机远山](docs/valley/mobile2.png) · [手机林下](docs/valley/mobile3.png)

河谷地形为原创合成，未使用现场测绘数据，目前没有达到实景摄影的效果。

## 源文件与资源

- [河谷建模工程与复建步骤](tools/Blender_Qingxi/README.md)
- [河谷素材署名](valley/CREDITS.md)与[来源清单](docs/valley_sources.json)
- [音乐与音效署名](CREDITS-AUDIO.md)
- [UE 项目所在的 main 分支](https://github.com/vattespraska-a11y/7891/tree/main)

本分支从当前 Godot 源码新建，未导入历史 Git 对象、旧引擎快照、成品包或本机缓存。
