# 铁路战争手机版 0.50 · 安卓构建

这份快照对应 `v0.50-android.1` 的安卓主包与 OpenGL 兼容包。仓库已包含手机工程、资源、字体和导入设置。无需安装电脑版游戏或另下资源包。

## 在 Windows 上准备工具

- [Godot 4.7.2 stable](https://godotengine.org/download/archive/4.7.2-stable/) 标准版和同版导出模板。用解压后的 `android_release.apk` 作导出模板。
- Python 3.12，用标准库即可。
- JDK 17、Android SDK Platform 36、Platform Tools 和 Build Tools 36.0.0。

在仓库根目录打开 PowerShell，按自己的安装位置修改下面四个路径。路径写到目录时不需要末尾的反斜杠。

```powershell
$env:GODOT = 'C:\Godot\Godot_v4.7.2-stable_win64.exe'
$env:GODOT_ANDROID_TEMPLATE = 'C:\Godot\templates\android_release.apk'
$env:JAVA_HOME = 'C:\Java\jdk-17'
$env:ANDROID_HOME = 'C:\Android\Sdk'
$env:PATH = "$env:JAVA_HOME\bin;$env:PATH"
python -B -X utf8 tools/build_android.py
```

构建会在 `out/` 下复制一份临时工程，重新导入资源、恢复 387 张图集的逻辑尺寸，再分别导出两个包。构建时 ADB 使用独立的本机端口。重新运行会更新同名的未签名文件。不要把编辑器生成的 `.godot/` 或本地签名配置提交到仓库。

| 输出文件 | 图形接口 |
| --- | --- |
| `out/Railway-0.50-Android-unsigned.apk` | Vulkan Mobile 优先，允许回退到 OpenGL |
| `out/Railway-0.50-GL-unsigned.apk` | OpenGL ES 3 |

## 工程与安装包的关系

[game/project.godot](game/project.godot) 的入口是 [mobile/phone.tscn](game/mobile/phone.tscn)。安卓的站场缓存、驾驶台、树木和图元优化已经合入工程。两款包使用同一套逻辑、音画和地图，构建脚本只切换渲染配置。用编辑器查看工程后，请仍用脚本生成安装包，以免跳过图集处理。

仓库去掉了原构建机的路径，油罐车图集的来源字段只保留模型文件名。原始发布包的签名、归档时间和导出元数据可能不同，重新生成的 APK 不会与签名包逐字节相同。

## 如何验签

自行构建的 APK **尚未签名，不能直接安装**。自用构建需要自己的签名，无法覆盖以原证书签名的安装包。为保留存档，请用独立的模拟器测试自签包。只想试玩请下载 [Release 里的已签名 APK](https://github.com/zhtak47/Railway-Mobile/releases/tag/v0.50-android.1)。

下面以把原版两个安装包放在仓库根目录为例。检查输出中的 v2、v3 验证结果以及签名者证书的 SHA-256。

```powershell
$signer = "$env:ANDROID_HOME\build-tools\36.0.0\apksigner.bat"
& $signer verify --verbose --print-certs Railway-0.50-Android.apk
& $signer verify --verbose --print-certs Railway-0.50-GL.apk
Get-Content signing/certificate.sha256
Get-FileHash -Algorithm SHA256 Railway-0.50-Android.apk, Railway-0.50-GL.apk
Get-Content signing/SHA256SUMS
```

[证书指纹](signing/certificate.sha256) 取自签名证书的 DER 编码，直接计算 PEM 文本的文件哈希会得到不同的值。两款 APK 的证书都是 `CN=Railway Local Test, O=Anprophet`。仓库只提供[公开证书](signing/railway-0.50-cert.pem)，没有签名私钥或口令。

引擎、字体、音效和美术的许可及署名见 [licenses](game/licenses/) 和[原工程资产记录](game/assets/ATTRIBUTION.md)。自行编译、修改和参与社区创作须遵守[永久非商业使用条款](LICENSE.md)。第三方素材各自适用原许可。
