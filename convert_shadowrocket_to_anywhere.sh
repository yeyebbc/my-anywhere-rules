#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  ./convert_shadowrocket_to_anywhere.sh [options] <shadowrocket-module-url-or-file>

Options:
  -n, --name NAME        Anywhere MITM rule set name. Default: derived from input filename.
  -o, --output DIR       Output directory. Default: current directory.
  --notes FILE           Conversion notes filename. Default: CONVERSION_NOTES.md
  --no-route             Do not generate the .arrs routing reject file.
  -h, --help             Show this help.

Examples:
  ./convert_shadowrocket_to_anywhere.sh -n AdultRAPlus -o rules \
    https://yfamilys.com/module/adultraplus.module

Generated files:
  <NAME>.amrs
  <NAME>Reject.arrs
  CONVERSION_NOTES.md
EOF
}

name=""
output_dir="."
notes_file="CONVERSION_NOTES.md"
generate_route=1
input=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    -n|--name)
      [ "$#" -ge 2 ] || { echo "Missing value for $1" >&2; exit 2; }
      name="$2"
      shift 2
      ;;
    -o|--output)
      [ "$#" -ge 2 ] || { echo "Missing value for $1" >&2; exit 2; }
      output_dir="$2"
      shift 2
      ;;
    --notes)
      [ "$#" -ge 2 ] || { echo "Missing value for $1" >&2; exit 2; }
      notes_file="$2"
      shift 2
      ;;
    --no-route)
      generate_route=0
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    --)
      shift
      break
      ;;
    -*)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
    *)
      if [ -n "$input" ]; then
        echo "Only one module URL or file is supported." >&2
        exit 2
      fi
      input="$1"
      shift
      ;;
  esac
done

if [ -z "$input" ]; then
  usage >&2
  exit 2
fi

if ! command -v python3 >/dev/null 2>&1; then
  echo "python3 is required." >&2
  exit 127
fi

mkdir -p "$output_dir"

python3 - "$input" "$name" "$output_dir" "$notes_file" "$generate_route" <<'PY'
from __future__ import annotations

import collections
import json
import os
from pathlib import Path
import re
import sys
import urllib.parse
import urllib.request

source, rule_name, output_dir, notes_file, generate_route_raw = sys.argv[1:6]
generate_route = generate_route_raw == "1"


def load_text(src: str) -> str:
    if re.match(r"^https?://", src, re.I):
        req = urllib.request.Request(src, headers={"User-Agent": "AnywhereRuleConverter/1.0"})
        with urllib.request.urlopen(req, timeout=30) as response:
            data = response.read()
        return data.decode("utf-8-sig")
    return Path(src).read_text(encoding="utf-8-sig")


def derive_name(src: str) -> str:
    if re.match(r"^https?://", src, re.I):
        path = urllib.parse.urlparse(src).path
        stem = Path(path).name or "ConvertedRules"
    else:
        stem = Path(src).name
    stem = re.sub(r"\.(module|conf|txt|list|ini)$", "", stem, flags=re.I)
    stem = re.sub(r"[^A-Za-z0-9_.-]+", "", stem)
    return stem or "ConvertedRules"


rule_name = rule_name or derive_name(source)
safe_name = re.sub(r"[^A-Za-z0-9_.-]+", "", rule_name) or "ConvertedRules"
output = Path(output_dir)

text = load_text(source)
sections: dict[str | None, list[tuple[int, str]]] = collections.defaultdict(list)
section: str | None = None
for lineno, line in enumerate(text.splitlines(), 1):
    stripped = line.strip()
    if not stripped or stripped.startswith("#"):
        continue
    section_match = re.match(r"^\[(.+?)\]$", stripped)
    if section_match:
        section = section_match.group(1)
        continue
    sections[section].append((lineno, stripped))


def csv_field(value: str | None) -> str:
    value = "" if value is None else str(value)
    if value == "" or value != value.strip() or "," in value or value.startswith('"'):
        return '"' + value.replace('"', '""') + '"'
    return value


def split_scheme_host(pattern: str):
    for prefix in ("^https?://", "^https://", "^http://"):
        if pattern.startswith(prefix):
            rest = pattern[len(prefix) :]
            slash = rest.find("/")
            if slash == -1:
                return prefix, rest, ""
            return prefix, rest[:slash], rest[slash:]
    return None, None, None


def escape_host_dots(host: str) -> str:
    out: list[str] = []
    in_class = False
    for idx, ch in enumerate(host):
        prev = host[idx - 1] if idx else ""
        nxt = host[idx + 1] if idx + 1 < len(host) else ""
        if ch == "[" and prev != "\\":
            in_class = True
        elif ch == "]" and prev != "\\":
            in_class = False
        if ch == "." and prev != "\\" and not in_class and nxt not in "*+?{":
            out.append(r"\.")
        else:
            out.append(ch)
    return "".join(out)


def normalize_pattern(pattern: str) -> str:
    pattern = pattern.strip().replace(r"\/", "/")
    if pattern.startswith(("https?://", "https://", "http://")):
        pattern = "^" + pattern
    prefix, host, rest = split_scheme_host(pattern)
    if prefix and host is not None:
        return prefix + escape_host_dots(host.lower()) + rest
    return pattern


PUBLIC_SUFFIX_BLOCK = {
    "com",
    "net",
    "org",
    "cn",
    "info",
    "com.cn",
    "net.cn",
    "org.cn",
    "gov.cn",
    "edu.cn",
}
LABEL_RE = re.compile(r"^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$")
PORT_PATTERNS = [
    re.compile(r":\\d\+\??$"),
    re.compile(r":\d+\??$"),
    re.compile(r"\(\?:\\:\\d\+\)\??$"),
    re.compile(r"\(\?:\:\\d\+\)\??$"),
]


def strip_port(host: str) -> str:
    host = host.rstrip("$")
    for pattern in PORT_PATTERNS:
        host = pattern.sub("", host)
    return re.sub(r":\d+$", "", host)


def is_ipv4(value: str) -> bool:
    parts = value.split(".")
    return len(parts) == 4 and all(part.isdigit() and 0 <= int(part) <= 255 for part in parts)


def is_ipv6(value: str) -> bool:
    return ":" in value and bool(re.fullmatch(r"[0-9a-f:.]+", value))


def valid_domain_suffix(value: str) -> bool:
    if not value or value in PUBLIC_SUFFIX_BLOCK:
        return False
    if is_ipv4(value) or is_ipv6(value):
        return True
    labels = value.split(".")
    return len(labels) >= 2 and not all(label.isdigit() for label in labels) and all(
        LABEL_RE.fullmatch(label) for label in labels
    )


def exact_literal_host(host: str) -> str | None:
    host = strip_port(host)
    if re.fullmatch(r"(?:\\?\d{1,3}\\?\.){3}\\?\d{1,3}", host):
        ip = host.replace(r"\.", ".")
        return ip if is_ipv4(ip) else None
    if is_ipv6(host):
        return host
    meta_stripped = host.replace(r"\.", "").replace(r"\-", "").replace(r"\:", "")
    if re.search(r"[()|+*?\[\]{}\\]", meta_stripped):
        return None
    literal = host.replace(r"\.", ".").replace(r"\-", "-").replace(r"\:", ":")
    return literal if valid_domain_suffix(literal) else None


def simple_alt_values(label: str) -> list[str]:
    if not re.fullmatch(r"^\(\??:?(?:[a-z0-9-]+\|)+[a-z0-9-]+\)$", label):
        return []
    inner = label[1:-1]
    if inner.startswith("?:") or inner.startswith("?>"):
        inner = inner[2:]
    values = inner.split("|")
    return values if all(LABEL_RE.fullmatch(value) for value in values) else []


def suffixes_from_host_regex(host: str) -> list[str]:
    exact = exact_literal_host(host)
    if exact:
        return [exact]

    host = strip_port(host).lower().rstrip("$")
    host = re.sub(r"\.\*$", "", host)
    host = re.sub(r"\.\+$", "", host)
    parts = host.split(r"\.")

    fixed: list[str] = []
    stop_index: int | None = None
    for idx in range(len(parts) - 1, -1, -1):
        if LABEL_RE.fullmatch(parts[idx]):
            fixed.insert(0, parts[idx])
        else:
            stop_index = idx
            break

    suffix = ".".join(fixed)
    if valid_domain_suffix(suffix):
        return [suffix]

    if suffix in PUBLIC_SUFFIX_BLOCK and stop_index is not None:
        expanded = [value + "." + suffix for value in simple_alt_values(parts[stop_index])]
        expanded = [value for value in expanded if valid_domain_suffix(value)]
        if expanded:
            return expanded

    fallback = list(
        re.finditer(
            r"((?:[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\\\.)+[a-z0-9](?:[a-z0-9-]*[a-z0-9])?)$",
            host,
        )
    )
    if fallback:
        suffix = fallback[-1].group(1).replace(r"\.", ".")
        if valid_domain_suffix(suffix):
            return [suffix]

    return []


def parse_url_rewrite(line: str):
    parts = line.rsplit(None, 1)
    if len(parts) != 2:
        return None
    left, action = parts
    if action == "302":
        left_parts = left.rsplit(None, 1)
        if len(left_parts) != 2:
            return None
        return left_parts[0], action, left_parts[1]
    return left, action, None


url_actions = collections.Counter()
converted_actions = collections.Counter()
script_types = collections.Counter()
script_features = collections.Counter()
converted_rules: list[tuple[int, str, list[str]]] = []
skipped_url: list[tuple[int, str, str]] = []
duplicates: list[tuple[int, str, int]] = []
seen_patterns: dict[str, int] = {}
hostnames: set[str] = set()
route_domains: collections.OrderedDict[str, int] = collections.OrderedDict()
route_sources: list[tuple[int, str, str, str]] = []

reject_actions = {"reject", "reject-200", "reject-dict", "reject-array", "reject-img"}
convertible_actions = reject_actions | {"302"}

for lineno, line in sections.get("URL Rewrite", []):
    parsed = parse_url_rewrite(line)
    if not parsed:
        skipped_url.append((lineno, line, "无法解析 URL Rewrite 行"))
        continue
    raw_pattern, action, target = parsed
    url_actions[action] += 1
    if action not in convertible_actions:
        skipped_url.append((lineno, line, f"动作 {action} 未转换"))
        continue

    pattern = normalize_pattern(raw_pattern)
    _, host, rest = split_scheme_host(pattern)
    suffixes = suffixes_from_host_regex(host) if host else []
    if not suffixes:
        skipped_url.append((lineno, line, "无法从 URL 正则可靠提取 MITM hostname 后缀"))
        continue
    if pattern in seen_patterns:
        duplicates.append((lineno, line, seen_patterns[pattern]))
        continue

    seen_patterns[pattern] = lineno
    hostnames.update(suffixes)

    if action == "reject-img":
        rule = ["0", "0", pattern, "3"]
    elif action == "reject-dict":
        rule = ["0", "0", pattern, "2", "{}"]
    elif action == "reject-array":
        rule = ["0", "0", pattern, "2", "[]"]
    elif action in ("reject", "reject-200"):
        rule = ["0", "0", pattern, "2", ""]
    else:
        if not re.match(r"^https?://[^/]+", target or "", re.I):
            skipped_url.append((lineno, line, "302 目标不是完整 HTTP(S) URL"))
            continue
        rule = ["0", "0", pattern, "1", target]

    converted_rules.append((lineno, action, rule))
    converted_actions[action] += 1

    exact = exact_literal_host(host) if host else None
    if action in reject_actions and exact and rest == "" and not (is_ipv4(exact) or is_ipv6(exact)):
        route_domains.setdefault(exact, lineno)
        route_sources.append((lineno, exact, action, raw_pattern))

for _, line in sections.get("Script", []):
    type_match = re.search(r"type=([^,]+)", line)
    script_types[type_match.group(1) if type_match else "<unknown>"] += 1
    for token in ("script-response-body", "script-request-body", "script-request-header", "script-response-header"):
        if token in line:
            script_features[token] += 1

mitm_raw: list[str] = []
if sections.get("MITM") and "=" in sections["MITM"][0][1]:
    mitm_raw = [
        item.strip()
        for item in sections["MITM"][0][1].split("=", 1)[1].replace("%APPEND%", "").split(",")
        if item.strip()
    ]

hostnames_sorted = sorted(hostnames, key=lambda item: (item.count("."), item))

amrs_lines = [
    f"# {rule_name} - Anywhere MITM RuleSet",
    f"# Converted from {source}",
    "",
    f"name = {rule_name}",
    "hostname = " + ", ".join(hostnames_sorted),
    "",
]
amrs_lines.extend(", ".join(csv_field(field) for field in rule) for _, _, rule in converted_rules)
amrs_lines.append("")

arrs_lines = [
    f"# {rule_name} connection-layer Reject - Anywhere Routing RuleSet",
    "# Only exact host-wide domain reject URL rules were promoted here.",
    "",
    f"name = {rule_name} Reject",
    "routing = 2",
]
if generate_route:
    arrs_lines.extend("2, " + domain for domain in sorted(route_domains))
arrs_lines.append("")

notes_lines = [
    f"# {rule_name} 转换说明",
    "",
    "## 输入来源",
    "",
    f"- Shadowrocket 模块：`{source}`",
    "",
    "## 发现的规则类型统计",
    "",
    f"- `[URL Rewrite]`：{len(sections.get('URL Rewrite', []))} 行",
]
for action in ["reject", "reject-200", "reject-dict", "reject-array", "reject-img", "302"]:
    notes_lines.append(f"  - `{action}`：{url_actions.get(action, 0)} 行")
notes_lines.extend(
    [
        f"  - 其他/未识别 URL Rewrite 动作：{sum(v for k, v in url_actions.items() if k not in ['reject', 'reject-200', 'reject-dict', 'reject-array', 'reject-img', '302'])} 行",
        f"- `[Script]`：{len(sections.get('Script', []))} 行",
    ]
)
for script_type, count in sorted(script_types.items()):
    notes_lines.append(f"  - `type={script_type}`：{count} 行")
for token in ["script-response-body", "script-request-body", "script-request-header", "script-response-header"]:
    notes_lines.append(f"  - 包含 `{token}`：{script_features.get(token, 0)} 行")
notes_lines.extend(
    [
        f"- `[MITM] hostname` 原始条目：{len(mitm_raw)} 个",
        "",
        "## 转换策略",
        "",
        "- `reject`、`reject-200`：转换为 Anywhere request-phase `rewrite`，sub-mode `2`（reject 200 text）。",
        "- `reject-img`：转换为 Anywhere request-phase `rewrite`，sub-mode `3`（reject 200 gif）。",
        "- `reject-dict`：转换为 Anywhere request-phase `rewrite`，sub-mode `2`，响应体为 `{}`。注意 Anywhere 该原生模式的 Content-Type 是 `text/plain; charset=utf-8`，不是 JSON Content-Type。",
        "- `reject-array`：转换为 Anywhere request-phase `rewrite`，sub-mode `2`，响应体为 `[]`。",
        "- `302`：转换为 Anywhere request-phase `rewrite`，sub-mode `1`。",
        "- URL 正则统一把 host 部分转为小写；未锚定但以 `http://`、`https://` 或 `https?://` 开头的规则补 `^`；未转义的 host 点号按字面域名补为 `\\.`。",
        "- `.amrs` 的 `hostname` 只来自已转换 URL/redirect 规则中可可靠提取的请求域名后缀，未照搬原模块 `[MITM] hostname` 的宽泛 wildcard/IP 列表。",
        "- `.arrs` 只接收“URL 正则仅为 scheme + 精确字面域名、没有 path/query 条件”的 reject 类规则。IP literal 和所有 path 级规则都留在 `.amrs` 做 MITM URL 级处理。",
        "",
        "## 输出内容",
        "",
        f"- `{safe_name}.amrs`：{len(converted_rules)} 条 MITM rewrite 规则，{len(hostnames_sorted)} 个 MITM hostname 后缀。",
    ]
)
for action in ["reject", "reject-200", "reject-dict", "reject-array", "reject-img", "302"]:
    notes_lines.append(f"  - 已转换 `{action}`：{converted_actions.get(action, 0)} 条")
if generate_route:
    notes_lines.append(f"- `{safe_name}Reject.arrs`：{len(route_domains)} 条连接层 Domain Suffix reject 规则。")
notes_lines.extend(
    [
        f"- `{notes_file}`：本说明文件。",
        "",
        "## 进入 .arrs 的规则",
        "",
    ]
)
if generate_route and route_sources:
    notes_lines.extend(
        f"- 第 {lineno} 行 `{action}`：`{domain}`（原始 pattern：`{raw}`）"
        for lineno, domain, action, raw in route_sources
    )
else:
    notes_lines.append("- 无。没有足够安全的整域名 reject 规则可提升到路由层，或本次禁用了路由文件生成。")

notes_lines.extend(
    [
        "",
        "## 未转换或需人工确认",
        "",
        f"- 外部脚本规则未转换：{len(sections.get('Script', []))} 行。原因：模块只给出 `script-path`/远程脚本引用，没有内联脚本源码；不逐个审计源码无法判断其 body 修改是否可安全落到 `body-json` / `body-replace`，也不能保证转成 Anywhere JavaScript 后语义等价。",
        f"- 原 `[MITM] hostname` 中未被已转换 URL 规则引用的条目未导入：原始 {len(mitm_raw)} 个，输出 {len(hostnames_sorted)} 个。原因：Anywhere 的 `hostname` 是 MITM 拦截入口，照搬 Shadowrocket `%APPEND%` 的宽泛 wildcard 会扩大拦截面。",
        f"- 重复 URL pattern 去重：{len(duplicates)} 条后续重复规则未输出；保留第一次出现以匹配 Shadowrocket/Anywhere 的先匹配优先语义。",
        f"- URL 规则未转换：{len(skipped_url)} 条。主要原因是动作不在可表达集合、302 目标不是完整 URL，或无法可靠提取 hostname。",
    ]
)
if skipped_url:
    notes_lines.extend(["", "### 未转换 URL 规则样例", ""])
    for lineno, line, reason in skipped_url[:30]:
        escaped_line = line.replace("`", r"\`")
        notes_lines.append(f"- 第 {lineno} 行：{reason}：`{escaped_line}`")
    if len(skipped_url) > 30:
        notes_lines.append(f"- 另有 {len(skipped_url) - 30} 条未列出。")

notes_lines.extend(
    [
        "",
        "## Anywhere 使用限制提示",
        "",
        "- HTTPS MITM 需要客户端安装并信任 Anywhere 生成的根证书。",
        "- 使用证书固定（certificate pinning）的 App 可能无法被 MITM；这类连接通常会握手失败或绕过规则。",
        "- Anywhere `rewrite` 的 `reject 200 text` 不能设置 JSON Content-Type；本次对 `reject-dict` / `reject-array` 优先保留响应体内容，而不是生成大量脚本。",
        "- 连接层 `.arrs` reject 比 MITM 更早生效，但只能安全用于确认整域名都应拒绝的域名；path 级广告接口不应粗暴提升为整域名 reject。",
        "",
    ]
)

(output / f"{safe_name}.amrs").write_text("\n".join(amrs_lines), encoding="utf-8", newline="\n")
if generate_route:
    (output / f"{safe_name}Reject.arrs").write_text("\n".join(arrs_lines), encoding="utf-8", newline="\n")
(output / notes_file).write_text("\n".join(notes_lines), encoding="utf-8", newline="\n")

print(
    json.dumps(
        {
            "name": rule_name,
            "amrs": str(output / f"{safe_name}.amrs"),
            "arrs": str(output / f"{safe_name}Reject.arrs") if generate_route else None,
            "notes": str(output / notes_file),
            "converted_rules": len(converted_rules),
            "hostnames": len(hostnames_sorted),
            "route_reject_domains": len(route_domains) if generate_route else 0,
            "skipped_url": len(skipped_url),
            "duplicates_removed": len(duplicates),
        },
        ensure_ascii=False,
        indent=2,
    )
)
PY
