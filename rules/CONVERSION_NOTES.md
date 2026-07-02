# AdultRAPlus 转换说明

## 输入来源

- Shadowrocket 模块：`https://yfamilys.com/module/adultraplus.module`
- Anywhere MITM 文档：`https://github.com/NodePassProject/Anywhere/blob/main/Documentations/MITM.md`
- 参考示例：`AmapBlockAD.amrs`、`AmapReject.arrs`

## 发现的规则类型统计

- `[URL Rewrite]`：2187 行
  - `reject`：797 行
  - `reject-200`：706 行
  - `reject-dict`：499 行
  - `reject-array`：0 行
  - `reject-img`：118 行
  - `302`：67 行
  - 其他/未识别 URL Rewrite 动作：0 行
- `[Script]`：374 行
  - `type=http-response`：374 行
  - 包含 `script-response-body`：0 行
  - 包含 `script-request-body`：0 行
  - 包含 `script-request-header`：1 行
  - 包含 `script-response-header`：4 行
- `[MITM] hostname` 原始条目：610 个

## 转换策略

- `reject`、`reject-200`：转换为 Anywhere request-phase `rewrite`，sub-mode `2`（reject 200 text）。
- `reject-img`：转换为 Anywhere request-phase `rewrite`，sub-mode `3`（reject 200 gif）。
- `reject-dict`：转换为 Anywhere request-phase `rewrite`，sub-mode `2`，响应体为 `{}`。注意 Anywhere 该原生模式的 Content-Type 是 `text/plain; charset=utf-8`，不是 JSON Content-Type。
- `reject-array`：转换为 Anywhere request-phase `rewrite`，sub-mode `2`，响应体为 `[]`。本模块中未发现该动作。
- `302`：Anywhere 可用 request-phase `rewrite` sub-mode `1` 表达，因此已转换为 302 redirect。
- URL 正则统一把 host 部分转为小写；未锚定但以 `http://`、`https://` 或 `https?://` 开头的规则补 `^`；未转义的 host 点号按字面域名补为 `\.`，避免域名匹配过宽。
- `.amrs` 的 `hostname` 只来自已转换 URL/redirect 规则中可可靠提取的请求域名后缀，未照搬原模块 `[MITM] hostname` 的宽泛 wildcard/IP 列表。
- 对动态子域名只能使用 Anywhere 支持的固定 suffix；若只能推断出公共后缀或无效域名，则该 URL 规则不转换。
- `.arrs` 只接收“URL 正则仅为 scheme + 精确字面域名、没有 path/query 条件”的 reject 类规则。IP literal 和所有 path 级规则都留在 `.amrs` 做 MITM URL 级处理。

## 输出内容

- `AdultRAPlus.amrs`：1857 条 MITM rewrite 规则，1151 个 MITM hostname 后缀。
  - 已转换 `reject`：540 条
  - 已转换 `reject-200`：660 条
  - 已转换 `reject-dict`：481 条
  - 已转换 `reject-array`：0 条
  - 已转换 `reject-img`：117 条
  - 已转换 `302`：59 条
- `AdultRAPlusReject.arrs`：12 条连接层 Domain Suffix reject 规则。
- `CONVERSION_NOTES.md`：本说明文件。

## 进入 .arrs 的规则

- 第 178 行 `reject-200`：`toblog.ctobsnssdk.com`（原始 pattern：`^https?:\/\/toblog\.ctobsnssdk\.com`）
- 第 194 行 `reject-200`：`t-dsp.pinduoduo.com`（原始 pattern：`^https?:\/\/t-dsp\.pinduoduo\.com`）
- 第 240 行 `reject-dict`：`smarket.dian.so`（原始 pattern：`^https?:\/\/smarket\.dian\.so`）
- 第 267 行 `reject`：`sdk1xyajs.data.kuiniuca.com`（原始 pattern：`^https?:\/\/sdk1xyajs\.data\.kuiniuca\.com`）
- 第 496 行 `reject-dict`：`mbank5.jsbchina.cn`（原始 pattern：`^https?:\/\/mbank5\.jsbchina\.cn:443`）
- 第 720 行 `reject-200`：`hc-ssp.sm.cn`（原始 pattern：`^https?:\/\/hc-ssp\.sm\.cn`）
- 第 806 行 `reject`：`fc-video.cdn.bcebos.com`（原始 pattern：`^https?:\/\/fc-video\.cdn\.bcebos\.com`）
- 第 908 行 `reject-dict`：`conf-darwin.xycdn.com`（原始 pattern：`^https?:\/\/conf-darwin\.xycdn\.com`）
- 第 1006 行 `reject-200`：`btrace.qq.com`（原始 pattern：`^https?:\/\/btrace\.qq\.com`）
- 第 1371 行 `reject-dict`：`adui.tg.meitu.com`（原始 pattern：`^https?:\/\/adui\.tg\.meitu\.com`）
- 第 1389 行 `reject-200`：`ad.seeyouyima.com`（原始 pattern：`^https?:\/\/ad\.seeyouyima\.com`）
- 第 2175 行 `reject-200`：`res1.hubcloud.com.cn`（原始 pattern：`^http:\/\/res1\.hubcloud\.com\.cn`）

## 未转换或需人工确认

- 外部脚本规则未转换：374 行。原因：模块只给出 `script-path`/远程脚本引用，没有内联脚本源码；不逐个审计源码无法判断其 body 修改是否可安全落到 `body-json` / `body-replace`，也不能保证转成 Anywhere JavaScript 后语义等价。
- 原 `[MITM] hostname` 中未被已转换 URL 规则引用的条目未导入：原始 610 个，输出 1151 个。原因：Anywhere 的 `hostname` 是 MITM 拦截入口，照搬 Shadowrocket `%APPEND%` 的宽泛 wildcard 会扩大拦截面。
- 重复 URL pattern 去重：234 条后续重复规则未输出；保留第一次出现以匹配 Shadowrocket/Anywhere 的先匹配优先语义。
- URL 规则未转换：96 条。主要原因是动作不在可表达集合、302 目标不是完整 URL，或无法可靠提取 hostname。

### 未转换 URL 规则样例

- 第 113 行：无法从 URL 正则可靠提取 MITM hostname 后缀：`^https?:\/\/www\.flyert\.com(\.cn)?\/.*\.php\?module=advis reject-dict`
- 第 126 行：无法从 URL 正则可靠提取 MITM hostname 后缀：`^https?:\/\/www\.(binance|yingwangtech)\.(com|info|net)\/bapi\/composite\/v1\/public\/market\/holiday-atmosphere reject-dict`
- 第 133 行：无法从 URL 正则可靠提取 MITM hostname 后缀：`^https?:\/\/weibointl\.api\.weibo\.c(n|om)\/portal\.php\?a=hot_search_users reject-dict`
- 第 297 行：无法从 URL 正则可靠提取 MITM hostname 后缀：`^https?:\/\/res\.kfc\.com.\cn\/advertisement\/ reject`
- 第 566 行：无法从 URL 正则可靠提取 MITM hostname 后缀：`^https?:\/\/m?api\.weibo\.c(n|om)\/\d\/hot\/hours_spotlight reject-dict`
- 第 567 行：无法从 URL 正则可靠提取 MITM hostname 后缀：`^https?:\/\/m?api\.weibo\.c(n|om)\/\d\/ad\/weibointl\? reject-dict`
- 第 568 行：无法从 URL 正则可靠提取 MITM hostname 后缀：`^https?:\/\/m?api\.weibo\.c(n|om)\/\d/push/daily reject-dict`
- 第 751 行：无法从 URL 正则可靠提取 MITM hostname 后缀：`^https?:\/\/gslb.*\.xima.*\.com\/ reject`
- 第 761 行：无法从 URL 正则可靠提取 MITM hostname 后缀：`^https?:\/\/gha\.ghac\.cn\:8081\/base\/app\/api\/ad\/query\?adType reject-200`
- 第 887 行：无法从 URL 正则可靠提取 MITM hostname 后缀：`^https?:\/\/cupid\.51job(app)?\.com\/open\/user-task\/user\/task\/init reject`
- 第 888 行：无法从 URL 正则可靠提取 MITM hostname 后缀：`^https?:\/\/cupid\.51job(app)?\.com\/open\/noauth\/index\/last-version reject-dict`
- 第 889 行：无法从 URL 正则可靠提取 MITM hostname 后缀：`^https?:\/\/cupid\.51job(app)?\.com\/open\/index\/recommend-infos reject`
- 第 890 行：无法从 URL 正则可靠提取 MITM hostname 后缀：`^https?:\/\/cupid\.51job(app)?\.com\/open\/index\/notice-infos reject-dict`
- 第 891 行：无法从 URL 正则可靠提取 MITM hostname 后缀：`^https?:\/\/cupid\.51job(app)?\.com\/open\/guide\/home-page-top reject`
- 第 892 行：无法从 URL 正则可靠提取 MITM hostname 后缀：`^https?:\/\/cupid\.51job(app)?\.com\/launch-hub\/open\/noauth\/popUp reject`
- 第 902 行：无法从 URL 正则可靠提取 MITM hostname 后缀：`^https?:\/\/creditcardapp\.bankcomm\.(com|cn)\/mappweb_interface\/common\/(qryPopAds|qryLaunchAds)\.do reject-200`
- 第 903 行：无法从 URL 正则可靠提取 MITM hostname 后缀：`^https?:\/\/creditcardapp\.bankcomm\.(com|cn)\/mappweb_interaction\/appInfo\/appNewestVersion reject-200`
- 第 904 行：无法从 URL 正则可靠提取 MITM hostname 后缀：`^https?:\/\/creditcard\.bankcomm\.(com|cn)\/tfimg\/public00\/M00\/[a-zA-Z0-9]{2}\/[a-zA-Z0-9]{2}\/[a-zA-Z0-9-]{30}\.(jpg|jpeg) reject`
- 第 1047 行：无法从 URL 正则可靠提取 MITM hostname 后缀：`^https?:\/\/appapi\.huazhu\.com:\d{4}\/client\/app\/getAppStartPage\/ reject-200`
- 第 1049 行：无法从 URL 正则可靠提取 MITM hostname 后缀：`^https?:\/\/appapi\.51job(app)?\.com\/api\/util\/get_version reject-dict`
- 第 1050 行：无法从 URL 正则可靠提取 MITM hostname 后缀：`^https?:\/\/appapi\.51job(app)?\.com\/api\/market\/(?>adtrace|get_launch|get_prompt) reject`
- 第 1200 行：无法从 URL 正则可靠提取 MITM hostname 后缀：`^https?:\/\/api\.moomoo\.com(\/v\d)?\/ad reject-200`
- 第 1349 行：无法从 URL 正则可靠提取 MITM hostname 后缀：`^https?:\/\/api-access\.[0-9a-zA-Z_-]+\.com\/api\/ad reject-200`
- 第 1466 行：无法从 URL 正则可靠提取 MITM hostname 后缀：`^https?:\/\/[a-zA-Z0-9_-]+(\.[a-zA-Z0-9_-]+){1,4}(:\d+)?\/.*?\/v\d\/(version$|notice\?|top_notice\?|advert\?position=[^2]+) reject-200`
- 第 1467 行：无法从 URL 正则可靠提取 MITM hostname 后缀：`^https?:\/\/[a-zA-Z0-9-]+(\.[a-zA-Z0-9-]+){1,3}(:\d+)?\/api\/v\d\/advert reject`
- 第 1468 行：无法从 URL 正则可靠提取 MITM hostname 后缀：`^https?:\/\/[^(apple|10010)]+\.(com|cn)\/(a|A)d(s|v)?(\/|\.js) reject-img`
- 第 1472 行：无法从 URL 正则可靠提取 MITM hostname 后缀：`^https?:\/\/[\d\.]+\/odin\/c1\/(channel\/ads|skin\/config)\? reject-dict`
- 第 1473 行：无法从 URL 正则可靠提取 MITM hostname 后缀：`^https?:\/\/[\d\.]+:\d{5}\/\?cmd=indexes reject`
- 第 1482 行：无法从 URL 正则可靠提取 MITM hostname 后缀：`^https?:\/\/2026.06.29/c415/v2.0.647 reject-200`
- 第 1487 行：无法从 URL 正则可靠提取 MITM hostname 后缀：`^https?:\/\/119\.29\.29\.\d+\/d reject-200`
- 另有 66 条未列出。

## Anywhere 使用限制提示

- HTTPS MITM 需要客户端安装并信任 Anywhere 生成的根证书。
- 使用证书固定（certificate pinning）的 App 可能无法被 MITM；这类连接通常会握手失败或绕过规则。
- Anywhere `rewrite` 的 `reject 200 text` 不能设置 JSON Content-Type；本次对 `reject-dict` / `reject-array` 优先保留响应体内容，而不是生成大量脚本。
- `body-json` / `body-replace` 是响应/请求体变换，不适合直接合成一个 reject 响应；URL 层拦截使用 `rewrite` 更合适。
- 连接层 `.arrs` reject 比 MITM 更早生效，但只能安全用于确认整域名都应拒绝的域名；path 级广告接口不应粗暴提升为整域名 reject。
