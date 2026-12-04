# myluci

为 **GL.iNet Slate 7 Pro（GL-BE10000）** 的 320 × 240 触摸屏制作的中英文 OpenWrt 界面。解锁后可以直接点进本机热点、无线中继、设备设置或更多工具。界面使用 ucode 和 LVGL，在路由器的小屏服务 `glinet-panel-ui` 中运行。LuCI 网页仍可单独使用。

| 本机热点 | MLO 频段 | 更多工具 |
| --- | --- | --- |
| ![在小屏选择要编辑的无线热点](docs/images/hotspot.png) | ![查看各频段的多链路可用状态](docs/images/mlo.png) | ![网络工具分类](docs/images/tools.png) |

## 小屏能做什么

- 在**本机热点**中，可以逐频段设置名称、密码、加密方式、隐藏网络、客户端隔离、信道和带宽。Wi-Fi 7 多链路热点可单独选择可用频段，具体组合取决于硬件、驱动和当地允许使用的信道。
- 打开**无线中继**可扫描附近网络，每行显示信号、加密方式、Wi-Fi 代际和频段。连接隐藏热点时，可以用拼音输入中文名称，也可以直接输入 SSID 的十六进制字节。
- 在**设备设置 → 语言 / Language** 中选择「简体中文」或「English」。切换后立即生效，重启后保留所选语言。自定义设备名称、热点 SSID 和密码按原样显示。
- 在**设备设置**中，可以更改首页和锁屏上的设备名称、调节屏幕亮度、设置休眠时间和解锁 PIN，也可以进入重启确认页。“设备登录密码”通过当前 root 密码验证后更新系统密码，在标准配置中用于 SSH 和 LuCI 登录。
- 从**更多工具**可以查看热点二维码、已连接设备、实时流量、无线电状态、物理端口、网络接口和系统状态。

输入热点、中继、设备登录密码或解锁 PIN 时，点“显示密码”可核对已输入的内容，再点“隐藏密码”即可遮住。进入下一个密码输入步骤时会重新遮住。

## 运行环境

已在 GL-BE10000、OpenWrt 官方 snapshot `r38717-22c74e201c`、Linux `6.18.66` 上实机使用。先确认当前固件的原版小屏能够点亮并响应触摸。项目依赖 OpenWrt 的屏幕驱动、LVGL 绑定、原版应用的公共模块和启动服务。

| 组件 | 用途 |
| --- | --- |
| `glinet-panel-ui`、`ucode-mod-lvgl` | 显示、触摸、小屏服务与标准页面资源 |
| `ucode-mod-nl80211`、`ucode-mod-digest`、`rpcd-mod-iwinfo` | 无线扫描、能力检查和配置更新 |
| `travelmate`、`iw`、`ip` 命令 | 中继配置、扫描设备管理 |
| `luci-base`、`rpcd-mod-rpcsys` | 从小屏验证和更新系统 root 密码 |

上述组件应来自与当前固件匹配的软件源。实机验证的上游应用与绑定版本见[第三方来源说明](THIRD_PARTY.md)。

## 安装

先在电脑上克隆仓库，并将下面的 `ROUTER` 改为路由器的管理地址。命令只传输当前提交中的应用和安装脚本。每次安装均在路由器的新临时目录中解包，目录名包含提交版本。

```sh
git clone https://github.com/ret2ntr/myluci.git
cd myluci
ROUTER=root@192.168.1.1
REV=$(git rev-parse --verify HEAD)
git archive --prefix="myluci-$REV/" "$REV" app scripts | ssh "$ROUTER" '
  set -e
  stage=$(mktemp -d /tmp/myluci.XXXXXX)
  trap "rm -rf $stage" EXIT
  tar -xf - -C "$stage"
  sh "$stage"/myluci-*/scripts/panel.sh install
'
```

安装脚本备份将被覆盖的文件，安装界面，再重启小屏服务。打开“本机热点”，按频段选择要编辑的热点。同名且同频段的热点还会显示各自的 OpenWrt 配置标识。点“开启”后选择“设置连接密码”会直接打开键盘，输入后点“完成”，回到编辑页点“保存”即可启用。返回键可取消本次密码输入。

在“本机热点”点“地区”，可以查看已保存的国家代码和驱动当前使用的地区。按设备实际使用地点选择地区，确认后会为共用无线芯片的三个频段保存设置并重载无线。中继和已连接的无线设备可能短暂断线。若驱动禁用了整个频段，或规则只允许监听，小屏会在信道设置中说明原因。

### 恢复安装前的小屏

在电脑上的仓库目录运行下面的命令。它通过 SSH 将恢复脚本直接交给路由器执行，路由器重启后也可以使用。如果重新打开了终端，先将 `ROUTER` 设为路由器的管理地址。

```sh
ssh "$ROUTER" 'sh -s -- restore' < scripts/panel.sh
```

恢复脚本从路由器的 `/root/.myluci-panel` 取回安装前的小屏程序文件。通过界面保存的热点设置、设备名称和密码仍由 OpenWrt 管理。

## 项目目录

```text
app/
  panel.uc       小屏程序入口
  pages/         首页、锁屏、热点、中继与设备工具
  subpages/      编辑器和详情页
  lib/           导航、控件、无线配置、输入法与系统设置
  fonts/         随项目提供的中文位图字体
scripts/         设备端安装与恢复脚本
tools/           在电脑上重建字体和拼音字表的脚本
docs/images/     实机界面截图
```

`app/` 对应设备上的 `/usr/share/ucode/glinet-panel-ui/`。其余上游模块由原版软件包提供。中文字体和拼音数据已包含在仓库里，修改普通页面后可以直接测试。新增汉字或调整字体时，可用 Python 3.10+、`lv_font_conv` 1.5.3 以及 Noto Sans CJK SC 重建资源。拼音生成器另需 ICU 的 `uconv`。

```sh
python3 tools/build_console_fonts.py /path/to/NotoSansCJKsc-Medium.otf
python3 tools/build_ssid_fonts.py /path/to/NotoSansCJKsc-Regular.otf
python3 tools/build_pinyin.py
```

小屏程序以上游 GPL-2.0-only 项目为基础。字体与拼音数据分别附带 SIL OFL 和 Unicode 许可。[来源、版本与许可全文](THIRD_PARTY.md)
