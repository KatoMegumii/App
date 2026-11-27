# MyFirstiOSApp

通过 Windows + GitHub Actions 免费云端编译环境构建的原生 SwiftUI iOS App（输出未签名 `.ipa`，可使用 LCSign 配合个人证书自签安装）。

## 如何获取 `.ipa`
1. 打开 GitHub 仓库顶部的 **Actions** 标签页。
2. 点击最新完成的 **Build Unsigned iOS IPA** 构建记录。
3. 在页面底部 **Artifacts** 区域下载 `MyFirstiOSApp-unsigned-ipa`（解压后即可得到 `MyFirstiOSApp-unsigned.ipa`）。
4. 使用 **LCSign** 导入该 `.ipa` 和你的 `.p12` / `.mobileprovision` 签名安装到 iPhone。
