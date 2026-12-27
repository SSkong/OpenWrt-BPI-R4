#!/usr/bin/env bash
# ==============================================================================
# 安装 BPI-R4 设备文件（目前只有开机脚本 optmount）
#
# 目录约定：device/bpi-r4/base-files/ 下的内容按「根文件系统相对路径」放置，
# 本脚本把它拷进 OpenWrt 的 target/linux/mediatek/filogic/base-files/。
# package/base-files 安装时会整体把 $(PLATFORM_SUBDIR)/base-files 拷进 rootfs，
# 所以 /etc/init.d/optmount 与 /etc/uci-defaults/99-optmount 会原样进镜像。
#
# 为什么不用 setup-device.sh：setup-device.sh 只改默认 IP / 主机名（文本替换），
# 设备文件用「拷目录」的方式加，和 H68K 仓的 install-h68k.sh 保持同一思路。
#
# 断言（匹配不到就 die，不静默跳过）：
#   1. 禁止 base-files 里出现 lib/preinit —— preinit 被 source，任何 exit 都会
#      杀进程导致无网络/无 SSH（H68K 2026-12-05 踩过）；
#   2. 源文件必须存在、必须是 LF；
#   3. 拷完后用 sh -n 做语法检查，不等到开机才发现。
#
# 用法：scripts/install-bpi-r4.sh <openwrt目录> [device/bpi-r4目录]
# ==============================================================================

set -uo pipefail
. "$(cd "$(dirname "$0")" && pwd)/lib.sh"

[ $# -ge 1 ] || usage_die "install-bpi-r4.sh <openwrt目录> [device/bpi-r4目录]"
enter "$1"

if [ $# -ge 2 ]; then
	DEV="$(cd "$2" && pwd)" || die "设备目录不存在: $2"
else
	DEV="$ROOT/device/bpi-r4"
fi
[ -d "$DEV" ] || die "设备目录不存在: $DEV"

SRC_BF="$DEV/base-files"
for f in etc/init.d/optmount etc/uci-defaults/99-optmount; do
	require_file "$SRC_BF/$f"
done

# ---------- 1. preinit 禁令 ----------
# 启动脚本只能进 init.d / uci-defaults；lib/preinit 是特例：它被 /etc/preinit
# 用 ". /lib/preinit/*" 逐个 source，里面出现 exit 会终止整个 preinit 进程。
[ ! -d "$SRC_BF/lib/preinit" ] ||
	die "device/bpi-r4/base-files 里不能有 lib/preinit（preinit 被 source，exit 会砖机）"

# ---------- 2. 落盘 ----------
step "安装 BPI-R4 base-files → mediatek/filogic/base-files"
# Windows 上 checkout 成 CRLF 会让脚本在设备上报 bad interpreter
check_no_crlf "$SRC_BF"
require_dir "target/linux/mediatek/filogic" \
	"源码树不对：找不到 target/linux/mediatek/filogic"
DST_BF="target/linux/mediatek/filogic/base-files"
ensure_dir "$DST_BF"
cp -a "$SRC_BF/." "$DST_BF/" || die "拷贝 base-files 失败"

# init.d 必须可执行（git 里通常只存 0644，靠这里补上权限）
for f in "$DST_BF/etc/init.d/"*; do
	[ -f "$f" ] && chmod 0755 "$f"
done

# ---------- 3. 语法检查 ----------
for f in "$DST_BF/etc/init.d/optmount" "$DST_BF/etc/uci-defaults/99-optmount"; do
	require_file "$f"
	sh -n "$f" || die "语法错误: $f"
done
# 每个 init.d 脚本都要有 START=NN，否则 rc.common 不知道挂哪一档
has_text 'START=99' "$DST_BF/etc/init.d/optmount" ||
	die "optmount 里没有 START=99"
# 必须保留「根在 SD 卡才动手」的护栏，否则 eMMC/其他根设备上也会乱建分区
has_text 'detect_root_part' "$DST_BF/etc/init.d/optmount" ||
	die "optmount 里没有 SD 卡检测（detect_root_part）"
# BPI-R4 的 SD 镜像写到更大的卡上时 GPT 备份表不在卡尾，必须 -f 修复后才能
# mkpart 到 100%；少了 -f 会在首次开机 mkpart 直接失败（实机验证过）
has_text 'parted -sf' "$DST_BF/etc/init.d/optmount" ||
	die "optmount 里缺少 parted -sf（GPT 备份表修复）"

sub "已合并 base-files（$(find "$SRC_BF" -type f | wc -l) 个文件：$(cd "$SRC_BF" && find . -type f | sed 's|^\./||' | tr '\n' ' ')）"
step "BPI-R4 base-files 安装完成"
