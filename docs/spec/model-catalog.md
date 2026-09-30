# 模型目录维护

> ChatGPT 网页版的模型大约每 1–2 个月换代一次,旧模型在继任者发布约 90 天后下线。
> 本文件写清:怎么判断一个 slug 还能不能用、新 slug 怎么启用、以及当前待验证的清单。

## 为什么这件事必须人工验证

对外的模型 id(`models.slug`)映射到上游的 `upstream_model_slug`。
上游认的是网页版内部的**灰度 slug**(如 `gpt-5-6`),不是品牌名(GPT-5.6)。

发错 slug 时上游**不报错**。可能出现两种情况,都违反"做不到就明确报错"的约定:

- 静默拒绝:下发一条隐藏的空 system message → 网关判为 `502 upstream_empty_output` 并退款
- 静默换模型:官方说明退役模型的会话会自动迁到继任者 → 用户以为在用 A,实际是 B

所以**只有本项目自己的 HAR 才算证据**。第三方项目的 fixture、博客、社区帖子只能用来
"预置 + 禁用",不能用来启用,更不能写进 `upstreamSlugFallbacks`。

## 怎么拿到真实 slug

1. 用对应档位的账号(Free / Plus / Pro 分别抓,档位不同 slug 可能不同)登录 chatgpt.com
2. DevTools → Network,过滤 `backend-api`
3. 两个来源任选:
   - `GET /backend-api/models` 的响应:`models[].slug` 与 `default_model_slug`
   - 实际发一条消息,看 `POST /backend-api/f/conversation` 请求体里的 `model` 字段
     —— **以这个为准**,目录里列的 slug 和浏览器实际发的不一定一样
     (2026-09 第三方 HAR 显示:目录写 `gpt-5-6-instant`,浏览器实发 `gpt-5-6`)
4. 记下:账号档位、日期、slug、是文本还是图像通路

## 怎么启用

1. 后台「模型配置」找到该行,确认 `upstream_model_slug` 是抓包值
2. 按 [`pricing.md`](pricing.md) 确认定价(新预置行的价格只是从同档位复制的占位)
3. 用**付费账号**发一条请求:

```bash
curl -sS $BASE/v1/chat/completions \
  -H "Authorization: Bearer $KEY" -H 'Content-Type: application/json' \
  -d '{"model":"gpt-5-6","messages":[{"role":"user","content":"用一句话说明你是哪个模型"}]}'
```

4. 判读:
   - 正常回答 → 打开 `enabled`,把 description 里的 `[请实测确认]` 删掉
   - `502 upstream_empty_output` → slug 被静默拒绝,保持禁用
   - 回答正常但自称是别的模型 → 可能被静默换模型,保持禁用并继续查

后台改 `upstream_model_slug` 立即生效(Registry 缓存 30s)。
DB 里的值只要不是裸品牌名(如 `gpt-5`),`upstreamSlugFallbacks` 就不会介入。

## 待验证清单(2026-09-30)

| 对外 slug | 现状 | 要验证什么 |
|---|---|---|
| `gpt-5` | 启用,经兜底映射发 `gpt-5-3` | `gpt-5-3` 已不在 2026-09 的第三方列表里,可能已被静默拒绝或换模型。失败就把这一行的 `upstream_model_slug` 改成抓包值,**不要改兜底表** |
| `gpt-5-3` / `gpt-5-4-thinking` / `gpt-5-mini` / `agent-mode` | 启用 + `[请实测确认]` | 2026-09 第三方抓取的列表里已没有,失败就禁用 |
| `gpt-5-6` / `gpt-5-6-thinking` / `gpt-5-6-t-mini` / `gpt-5-6-mini` | **禁用**,预置 | slug 只有第三方证据。`gpt-5-6-thinking` 在网页版另带 `thinking_effort` 字段,本网关不发,缺省是否被接受未知 |
| 图像:`gpt-image-2` 及其别名 | 上游 slug 已改为 `auto` | `auto` 有本项目 HAR(Plus,2026-04),但 2026-09 第三方 HAR 显示浏览器 Images 页发的是 `gpt-5-6`。付费号出图失败就在后台改成抓包值 |

为什么 `gpt-5-3-instant` 禁用而 `gpt-5-3` 只标注:前者对应的产品(GPT-5.3 Instant)有官方
退役公告;后者在 2026-04 的列表里是另一个条目,对应哪个产品未经证实,够不上"官方来源 + 日期已过"。

已确认退役并禁用的(官方来源 + 日期已过):`o3`、`gpt-5-1`、`gpt-5-2`、`gpt-5-2-instant`、
`gpt-5-2-thinking`、`gpt-5-3-instant`、`gpt-5-t-mini`。依据写在迁移
`20260930000001_models_catalog_2026_09.sql` 的注释里。

## 即将发生

- **GPT-5.5 于 2026-10-14 从 ChatGPT 退役**(learn.chatgpt.com,2026-09-14 公告)。
  目录里没有 `gpt-5-5*`,不直接受影响;但若运维自行加过,届时需要禁用。
- 官方 API 的 `gpt-image-1` 2026-10-23 关停、`gpt-image-1.5` 2026-12-01 关停。
  这只影响官方 API,本网关的同名别名继续可用 —— 存量客户端还会发这些名字。

## 刻意不做的

- **不加 GPT-6 系列**:官方明确 GPT-6 Sol / Luna 不在 Chat 里;GPT-6 Astra 在 Chat 里叫
  GPT-6 Pro,只对 Pro 档开放,而调度器派账号时不看档位,会派到 Plus 号上失败。
- **不加 `gpt-5-6-pro` / `gpt-6-pro`**:同上,只对 Pro 档开放。
- **不往上游 payload 加 `thinking_effort`**:改 payload 形状需要本项目 HAR,
  且第三方来源对合法取值有分歧(非法值上游返回 422)。
- **不加带点号的 API 名别名(`gpt-5.6` 等)**:把它映射到网页版 slug 属于静默换模型。
  `gpt-5-6` 实测通过后,运维可在后台自行加别名。
