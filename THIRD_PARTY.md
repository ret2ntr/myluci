# 第三方来源与许可证

## OpenWrt 小屏应用

本项目基于 John Crispin 维护的 `glinet-panel-ui` 和 `ucode-mod-lvgl`。两者的上游代码均采用 **GPL-2.0-only**。作为上游应用修改版本发布的小屏程序遵循该许可证。字体和拼音数据的许可列在下方。[GPL 第 2 版全文](LICENSES/GPL-2.0-only.txt)

| 上游项目 | 对照版本 | 本仓库的改动 |
| --- | --- | --- |
| `glinet-panel-ui` | [61df0a12](https://github.com/blogic/glinet-panel-ui/tree/61df0a1297c3831e2b89940efe9d41ecade70a2f) | 修改应用入口 `app/panel.uc`，改写无线电状态、接口列表与详情、端口详情、亮度和 PIN 小键盘。 |
| `ucode-mod-lvgl` | [df617f00](https://github.com/blogic/ucode-mod-lvgl/tree/df617f0018616bd860ad1a0a1aa77e088ce7b1d4) | `app/lib/console_runtime.uc` 改自上游 `ucode/lvgl/runtime.uc`，`console_view.uc` 改写上游页面导航与生命周期。 |

OpenWrt 的两个软件包记录了上述源码版本与许可证。设备上的 `lv.so`、`lvgl.*` 模块、通用图标和 Inter 字体由 `ucode-mod-lvgl` 提供。应用启动脚本和未覆盖的模块由 `glinet-panel-ui` 提供。[应用包定义](https://github.com/openwrt/packages/blob/ce2fcbf76fae056198ac7995849f2e74a1c63bd2/utils/glinet-panel-ui/Makefile) · [绑定包定义](https://github.com/openwrt/packages/blob/ce2fcbf76fae056198ac7995849f2e74a1c63bd2/utils/ucode-mod-lvgl/Makefile)

## 中文字体

`app/fonts/console-*.bin` 由 **Noto Sans CJK SC Medium** 转换，`app/fonts/ssid-*.bin` 由 **Noto Sans CJK SC Regular** 转换。原字体版权为 © 2014–2021 Adobe，许可证为 **SIL Open Font License 1.1**。发布的字体经过字符筛选、位图转换和行高调整。`console-coverage.txt` 记录界面字体实际包含的非 ASCII 字符。[随字体附带的版权声明与许可证](app/fonts/OFL.txt) · [Noto CJK Sans 2.004](https://github.com/notofonts/noto-cjk/tree/Sans2.004)

## 拼音字表与中英文地区名称

`app/lib/pinyin/characters.json` 使用 ICU 78.3 的 `Han-Latin`、`Simplified-Traditional` 转写数据生成，再按小屏使用场景调整候选字顺序和部分多音字读音。`app/subpages/wireless_country.uc` 中的中文地区名与 `app/lib/i18n_wifi.uc` 中的英文地区名也来自 ICU 78.3。Unicode 数据采用 **Unicode License v3**，版权归 Unicode, Inc.（2016–2025）所有。仓库保留 ICU 发行版随附的完整许可与第三方声明。[随字表附带的许可证](app/lib/pinyin/UNICODE-LICENSE) · [ICU 78.3 上游许可证](https://github.com/unicode-org/icu/blob/release-78.3/LICENSE)
