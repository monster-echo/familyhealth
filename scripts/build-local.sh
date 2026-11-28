#!/usr/bin/env bash
# 本地构建 / 签名家康档 HAP。
#
# 用法：
#   ./scripts/build-local.sh --unsigned              # 只跑 hvigor assembleHap，输出未签名 HAP
#   ./scripts/build-local.sh --sign debug            # 调试证书本地签名（可真机 hdc 直装）
#   ./scripts/build-local.sh --sign release          # 发布证书本地签名（仅 AGC/渠道分发）
#   ./scripts/build-local.sh --help
#
# 工具链默认使用裁剪版 ~/harmony-cli（与 CI 的 TOOLCHAIN_VERSION 一致），
# 可用 HARMONY_CLI / DEVECO_SDK_HOME / NODE_HOME / BUILD_MODE 覆盖。
#
# 签名材料（均不提交 git）：
#   HARMONY_KEYSTORE           .p12 路径
#   HARMONY_CERT               .cer 路径
#   HARMONY_PROFILE            .p7b 路径
#   HARMONY_KEY_ALIAS          证书别名
#   HARMONY_KEYSTORE_PASSWORD  keystore 密码
#   HARMONY_KEY_PASSWORD       key 密码
# 未显式设置时，先读 ~/.local 之外的 .local/harmony-release/secrets.env（KEY=VALUE），
# 再回退到 .local/harmony-release/familyhealth-<mode>.{p12,cer,p7b}。
set -euo pipefail

PROJ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CLI="${HARMONY_CLI:-$HOME/harmony-cli}"
SIGN_DIR="${SIGN_DIR:-$PROJ/.local/harmony-release}"
SIGN_TOOL_REL="sdk/default/openharmony/toolchains/lib/hap-sign-tool.jar"

MODE="unsigned"
SIGN_MODE=""

usage() {
  cat <<'EOF'
本地构建 / 签名家康档 HAP。

用法：
  ./scripts/build-local.sh --unsigned              # 只跑 hvigor assembleHap，输出未签名 HAP
  ./scripts/build-local.sh --sign debug            # 调试证书本地签名（可真机 hdc 直装）
  ./scripts/build-local.sh --sign release          # 发布证书本地签名（仅 AGC/渠道分发）
  ./scripts/build-local.sh --help

工具链默认使用裁剪版 ~/harmony-cli（与 CI 的 TOOLCHAIN_VERSION 一致），
可用 HARMONY_CLI / DEVECO_SDK_HOME / NODE_HOME / BUILD_MODE 覆盖。

签名材料（均不提交 git，放在 .local/harmony-release/）：
  HARMONY_KEYSTORE           .p12 路径
  HARMONY_CERT               .cer 路径
  HARMONY_PROFILE            .p7b 路径
  HARMONY_KEY_ALIAS          证书别名
  HARMONY_KEYSTORE_PASSWORD  keystore 密码
  HARMONY_KEY_PASSWORD       key 密码
EOF
}

die() {
  echo ""
  echo "❌ $*" >&2
  exit 2
}

while [ $# -gt 0 ]; do
  case "$1" in
    --unsigned)
      MODE="unsigned"
      SIGN_MODE=""
      shift
      ;;
    --sign)
      MODE="sign"
      shift
      [ $# -gt 0 ] || die "--sign 需要参数：debug 或 release"
      SIGN_MODE="$1"
      case "$SIGN_MODE" in
        debug|release) ;;
        *) die "--sign 只支持 debug 或 release，收到：$SIGN_MODE" ;;
      esac
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      die "未知参数：$1（用 --help 查看用法）"
      ;;
  esac
done

# ---------- 1. 定位 Node 与工具链 ----------
if [ -n "${NODE_HOME:-}" ] && [ -x "$NODE_HOME/bin/node" ]; then
  NODE_BIN="$NODE_HOME/bin"
elif command -v node >/dev/null 2>&1; then
  NODE_BIN="$(dirname "$(command -v node)")"
  NODE_HOME="$(dirname "$NODE_BIN")"
elif [ -x "$HOME/.local/node/bin/node" ]; then
  NODE_BIN="$HOME/.local/node/bin"
  NODE_HOME="$HOME/.local/node"
elif [ -x "/Applications/DevEco-Studio.app/Contents/tools/node/bin/node" ]; then
  NODE_BIN="/Applications/DevEco-Studio.app/Contents/tools/node/bin"
  NODE_HOME="/Applications/DevEco-Studio.app/Contents/tools/node"
else
  die "找不到 node。请安装 Node 18+，或设置 NODE_HOME=/path/to/node（需存在 bin/node）。"
fi

[ -x "$CLI/tools/hvigor/bin/hvigorw" ] || die "找不到 hvigorw：$CLI/tools/hvigor/bin/hvigorw
请先准备裁剪工具链（参考 scripts/pack-toolchain.sh / CI workflow）：
  HARMONY_CLI=$HOME/harmony-cli 需要包含 tools/{hvigor,ohpm} 与 sdk/default"
[ -d "$CLI/sdk/default" ] || die "找不到 SDK：$CLI/sdk/default（设置 DEVECO_SDK_HOME 或 HARMONY_CLI）"

export DEVECO_SDK_HOME="${DEVECO_SDK_HOME:-$CLI/sdk}"
export NODE_HOME
export PATH="$CLI/tools/hvigor/bin:$CLI/tools/ohpm/bin:$NODE_BIN:$PATH"
export NODE_PATH="$PROJ/node_modules${NODE_PATH:+:$NODE_PATH}"

# 按签名模式选择 hvigor 的 buildMode：未签名默认 debug（保留 hilog，便于真机定位）
if [ "$MODE" = "unsigned" ]; then
  BUILD_MODE="${BUILD_MODE:-debug}"
else
  BUILD_MODE="${BUILD_MODE:-$SIGN_MODE}"
fi

echo "== 家康档本地构建 =="
echo "工程：$PROJ"
echo "工具链：${CLI}（$(cat "$CLI/toolchain-version" 2>/dev/null || echo '版本未知')）"
echo "SDK：$DEVECO_SDK_HOME"
echo "模式：$MODE ${SIGN_MODE:+($SIGN_MODE)}｜hvigor buildMode=$BUILD_MODE"
echo ""

# ---------- 2. hvigor 构建未签名 HAP ----------
cd "$PROJ"
hvigorw --mode module -p module=entry@default -p product=default -p buildMode="$BUILD_MODE" assembleHap --no-daemon

UNSIGNED_HAP="$(find "$PROJ/entry/build" -name '*-unsigned.hap' -type f 2>/dev/null | head -1)"
[ -n "$UNSIGNED_HAP" ] || die "构建结束但未找到 *-unsigned.hap。
请检查 hvigor 输出与 entry/build/default/outputs/default/ 目录。"
echo ""
echo "✅ 未签名 HAP：$UNSIGNED_HAP"

if [ "$MODE" = "unsigned" ]; then
  echo ""
  echo "提示：未签名 HAP 不能直接安装到真机（hdc install 会报 sign info inconsistent / 9568332）。"
  echo "      需要真机验收时："
  echo "        1) 配置签名材料后执行 ./scripts/build-local.sh --sign debug"
  echo "        2) 或直接用 DevEco Studio 运行调试（自动调试签名）"
  exit 0
fi

# ---------- 3. 本地签名 ----------
load_secret() {
  # $1 = 变量名；优先环境变量，其次 secrets.env
  local name="$1"
  if [ -n "${!name:-}" ]; then
    printf '%s' "${!name}"
    return 0
  fi
  if [ -f "$SIGN_DIR/secrets.env" ]; then
    grep -E "^${name}=" "$SIGN_DIR/secrets.env" | head -1 | cut -d= -f2- | tr -d "'" || true
  fi
}

SIGN_TOOL="$CLI/$SIGN_TOOL_REL"
[ -f "$SIGN_TOOL" ] || SIGN_TOOL="/Applications/DevEco-Studio.app/Contents/$SIGN_TOOL_REL"

KEYSTORE="${HARMONY_KEYSTORE:-$(load_secret HARMONY_KEYSTORE)}"
CERT="${HARMONY_CERT:-$(load_secret HARMONY_CERT)}"
PROFILE="${HARMONY_PROFILE:-$(load_secret HARMONY_PROFILE)}"
ALIAS="${HARMONY_KEY_ALIAS:-$(load_secret HARMONY_KEY_ALIAS)}"
KEYSTORE_PASSWORD="${HARMONY_KEYSTORE_PASSWORD:-$(load_secret HARMONY_KEYSTORE_PASSWORD)}"
KEY_PASSWORD="${HARMONY_KEY_PASSWORD:-$(load_secret HARMONY_KEY_PASSWORD)}"

[ -n "$KEYSTORE" ] || KEYSTORE="$SIGN_DIR/familyhealth-$SIGN_MODE.p12"
[ -n "$CERT" ] || CERT="$SIGN_DIR/familyhealth-$SIGN_MODE.cer"
[ -n "$PROFILE" ] || PROFILE="$SIGN_DIR/familyhealth-$SIGN_MODE.p7b"
[ -n "$ALIAS" ] || ALIAS="familyhealth-$SIGN_MODE"

missing=""
for f in "$KEYSTORE" "$CERT" "$PROFILE"; do
  [ -f "$f" ] || missing="$missing $f"
done
if [ -n "$missing" ] || [ -z "$KEYSTORE_PASSWORD" ] || [ -z "$KEY_PASSWORD" ] || [ ! -f "$SIGN_TOOL" ]; then
  echo ""
  echo "=========================================================="
  echo "⚠️  没有可用的签名材料，已跳过签名（构建本身成功）。"
  echo "=========================================================="
  [ -n "$missing" ] && echo "缺少文件：$missing"
  [ -z "$KEYSTORE_PASSWORD" ] && echo "缺少：HARMONY_KEYSTORE_PASSWORD（keystore 密码）"
  [ -z "$KEY_PASSWORD" ] && echo "缺少：HARMONY_KEY_PASSWORD（key 密码）"
  [ ! -f "$SIGN_TOOL" ] && echo "缺少签名工具：$SIGN_TOOL"
  echo ""
  echo "准备方式（任选其一）："
  echo "  A. 在 AGC 生成发布证书/Profile，或从 DevEco Studio 导出调试证书，然后："
  echo "     mkdir -p \"$SIGN_DIR\""
  echo "     cp <your>.p12  \"$SIGN_DIR/familyhealth-$SIGN_MODE.p12\""
  echo "     cp <your>.cer  \"$SIGN_DIR/familyhealth-$SIGN_MODE.cer\""
  echo "     cp <your>.p7b  \"$SIGN_DIR/familyhealth-$SIGN_MODE.p7b\""
  echo "     cat > \"$SIGN_DIR/secrets.env\" <<'EOF'"
  echo "HARMONY_KEY_ALIAS=familyhealth-$SIGN_MODE"
  echo "HARMONY_KEYSTORE_PASSWORD=******"
  echo "HARMONY_KEY_PASSWORD=******"
  echo "EOF"
  echo "  B. 或直接导出环境变量：HARMONY_KEYSTORE / HARMONY_CERT / HARMONY_PROFILE /"
  echo "     HARMONY_KEY_ALIAS / HARMONY_KEYSTORE_PASSWORD / HARMONY_KEY_PASSWORD"
  echo ""
  echo "  C. 只想验证编译：./scripts/build-local.sh --unsigned"
  echo ""
  echo "签名材料目录已在 .gitignore 中（.local/），不会提交到仓库。"
  exit 2
fi

command -v java >/dev/null 2>&1 || die "找不到 java。签名需要 JDK/JRE 17（或 DevEco 自带 JBR）。"
mkdir -p "$SIGN_DIR"
OUT="$SIGN_DIR/familyhealth-$SIGN_MODE-signed.hap"

echo ""
echo "== 签名（${SIGN_MODE}）=="
java -jar "$SIGN_TOOL" sign-app \
  -mode localSign \
  -keyAlias "$ALIAS" \
  -keyPwd "$KEY_PASSWORD" \
  -appCertFile "$CERT" \
  -profileFile "$PROFILE" \
  -inFile "$UNSIGNED_HAP" \
  -outFile "$OUT" \
  -signAlg SHA256withECDSA \
  -keystoreFile "$KEYSTORE" \
  -keystorePwd "$KEYSTORE_PASSWORD" \
  -compatibleVersion 12 \
  -signCode 1

SIZE="$(wc -c < "$OUT" | tr -d ' ')"
echo ""
echo "✅ [$SIGN_MODE] 签名 HAP：${OUT}（$SIZE bytes）"
echo "安装到真机（示例）："
echo "  hdc install -r \"$OUT\""
echo "  hdc shell aa start -a EntryAbility -b tech.zhongbei.familyhealth"
