-- +goose Up

-- ============================================================
-- 2026-09-30 模型目录刷新(依据与验证步骤见 docs/spec/model-catalog.md)
--
-- 本迁移只含普通 UPDATE / INSERT,刻意不用 StatementBegin/End:
-- goose 按语句逐条执行,不依赖 DSN 开 multiStatements=true。
-- 字符串里的分号一律用全角"；",避免 goose 在行尾误切语句。
-- 不改任何已有行的价格(docs/spec/pricing.md)。
-- ============================================================

-- ------------------------------------------------------------
-- 1) 已确认退役:官方来源 + 日期已过 → 禁用。
--    禁用后调用方拿到明确的 404 model_not_found,而不是被上游静默拒绝
--    或静默换成别的模型(两种都违反"做不到就明确报错"的约定)。
--    o3:Model Release Notes「Retiring OpenAI o3 and GPT-4.5」(2026-05-28 公告)
--    GPT-5.1:help 文章 20001051「As of March 11, 2026」
--    GPT-5.2 全系:ChatGPT Release Notes 2026-06-18 条目「As of June 12, 2026」
--    GPT-5.3 Instant:openai.com/index/gpt-5-5-instant(2026-05-05),付费用户保留三个月
--    GPT-5 Thinking Mini:Model Release Notes「GPT-5.4 mini in ChatGPT」(2026-03-18),30 天后不再可选
-- ------------------------------------------------------------
UPDATE `models` SET `enabled` = 0, `description` = 'o3 [已退役 2026-08-26] ChatGPT 网页版已移除' WHERE `slug` = 'o3';
UPDATE `models` SET `enabled` = 0, `description` = 'GPT-5.1 [已退役 2026-03-11]' WHERE `slug` = 'gpt-5-1';
UPDATE `models` SET `enabled` = 0, `description` = 'GPT-5.2 [已退役 2026-06-12]' WHERE `slug` = 'gpt-5-2';
UPDATE `models` SET `enabled` = 0, `description` = 'GPT-5.2 Instant [已退役 2026-06-12]' WHERE `slug` = 'gpt-5-2-instant';
UPDATE `models` SET `enabled` = 0, `description` = 'GPT-5.2 Thinking [已退役 2026-06-12]' WHERE `slug` = 'gpt-5-2-thinking';
UPDATE `models` SET `enabled` = 0, `description` = 'GPT-5.3 Instant [已退役 约 2026-08-05：官方 2026-05-05 称付费用户再保留三个月]' WHERE `slug` = 'gpt-5-3-instant';
UPDATE `models` SET `enabled` = 0, `description` = 'GPT-5 Thinking Mini [已退役 约 2026-04-17：官方 2026-03-18 称 30 天后不再可选]' WHERE `slug` = 'gpt-5-t-mini';

-- ------------------------------------------------------------
-- 2) 疑似退役:只有第三方证据(2026-09 抓取的 /backend-api/models 里没有)→ 只标注,不改 enabled。
--    gpt-5 经兜底映射实际发给上游的是 gpt-5-3,所以一并标注。
-- ------------------------------------------------------------
UPDATE `models`
   SET `description` = CONCAT(`description`, ' [请实测确认：2026-09 第三方抓取的网页版模型列表中无此 slug]')
 WHERE `slug` IN ('gpt-5', 'gpt-5-3', 'gpt-5-4-thinking', 'gpt-5-mini', 'agent-mode')
   AND `description` NOT LIKE '%请实测确认%';

-- ------------------------------------------------------------
-- 3) 图像模型的上游 slug:gpt-5-3 → auto。
--    gpt-5-3 已不在 2026-09 的网页版模型列表里。auto 有本项目 HAR(Plus,2026-04,
--    图像通路,见 API_NOTES.md),也是免费号出图一直在用的值。
--    出图引擎由 system_hints=["picture_v2"] 与账号档位决定,不由 model 字段决定,
--    所以换成 auto 不会降级引擎。只改仍停在 gpt-5-3 的行,不覆盖人工配置。
--    上线后用付费号实测一次出图,失败就在后台改回。
--    必须排在第 4 节之前:别名会复制 gpt-image-2 当时的 upstream slug。
-- ------------------------------------------------------------
UPDATE `models` SET `upstream_model_slug` = 'auto'
 WHERE `type` = 'image' AND `upstream_model_slug` = 'gpt-5-3';

-- ------------------------------------------------------------
-- 4) 官方在产图像 id 的别名 → gpt-image-2 同一上游通路,价格沿用 gpt-image-2。
--    gpt-image-2.5-flare / -sunburst:API 2026-09-08 发布,官方示例用 sunburst。
--    gpt-image-1.5:Open WebUI / LobeChat 内置此名,官方 API 2026-12-01 关停。
--    别名只在迁移时复制一次 upstream slug,之后后台再改 gpt-image-2 不会同步到别名。
--    刻意不加带日期的快照 id(gpt-image-2.5-*-2026-09-08)与 chatgpt-image-latest:
--    快照的语义是冻结行为,网页版上游兑现不了。
--    ON DUPLICATE 不覆盖价格；但会把 enabled 置 1(与 20260820000002 同),
--    否则 Down(只禁用不删行)之后再 Up,别名会永久停在禁用状态。
--    价格同样只复制一次:后台改 gpt-image-2 的价格时,别名要一起改。
-- ------------------------------------------------------------
INSERT INTO `models`
    (`slug`, `type`, `upstream_model_slug`, `input_price_per_1m`, `output_price_per_1m`,
     `image_price_per_call`, `description`, `enabled`)
SELECT 'gpt-image-2.5-flare', 'image', m.`upstream_model_slug`, 0, 0, m.`image_price_per_call`,
       '别名 → gpt-image-2 同一上游通路；网页版 2026-09-08 起逐步切换到 Images 2.5，网关无法指定 Flare/Sunburst 变体；价格沿用 gpt-image-2', 1
  FROM `models` m WHERE m.`slug` = 'gpt-image-2'
ON DUPLICATE KEY UPDATE
    `type`                = VALUES(`type`),
    `upstream_model_slug` = VALUES(`upstream_model_slug`),
    `description`         = VALUES(`description`),
    `enabled`             = 1;

INSERT INTO `models`
    (`slug`, `type`, `upstream_model_slug`, `input_price_per_1m`, `output_price_per_1m`,
     `image_price_per_call`, `description`, `enabled`)
SELECT 'gpt-image-2.5-sunburst', 'image', m.`upstream_model_slug`, 0, 0, m.`image_price_per_call`,
       '别名 → gpt-image-2 同一上游通路；网页版 2026-09-08 起逐步切换到 Images 2.5，网关无法指定 Flare/Sunburst 变体；价格沿用 gpt-image-2', 1
  FROM `models` m WHERE m.`slug` = 'gpt-image-2'
ON DUPLICATE KEY UPDATE
    `type`                = VALUES(`type`),
    `upstream_model_slug` = VALUES(`upstream_model_slug`),
    `description`         = VALUES(`description`),
    `enabled`             = 1;

INSERT INTO `models`
    (`slug`, `type`, `upstream_model_slug`, `input_price_per_1m`, `output_price_per_1m`,
     `image_price_per_call`, `description`, `enabled`)
SELECT 'gpt-image-1.5', 'image', m.`upstream_model_slug`, 0, 0, m.`image_price_per_call`,
       '别名 → gpt-image-2（兼容官方在产 slug，官方 API 2026-12-01 关停）；价格沿用 gpt-image-2', 1
  FROM `models` m WHERE m.`slug` = 'gpt-image-2'
ON DUPLICATE KEY UPDATE
    `type`                = VALUES(`type`),
    `upstream_model_slug` = VALUES(`upstream_model_slug`),
    `description`         = VALUES(`description`),
    `enabled`             = 1;

-- ------------------------------------------------------------
-- 5) 预置 2026-09 网页版在用的 chat slug,一律 enabled=0 等待实测。
--    slug 只有第三方证据(已脱敏的实抓 fixture,2026-09-19),按约定不能直接启用。
--    本网关的免费号会被降级为 auto,所以只有付费账号池会用到这些 slug。
--    价格从同档位已有行复制,不写新数字；启用前请按 docs/spec/pricing.md 确认定价。
--    源行若已被后台软删除(slug 被改名成 slug#del<id>),对应 INSERT 插入 0 行且不报错。
--    刻意不加 gpt-5-6-instant:第三方 HAR 显示浏览器 Instant 档实际发的是 gpt-5-6。
-- ------------------------------------------------------------
INSERT INTO `models`
    (`slug`, `type`, `upstream_model_slug`, `input_price_per_1m`, `output_price_per_1m`,
     `cache_read_price_per_1m`, `image_price_per_call`, `description`, `enabled`)
SELECT 'gpt-5-6', 'chat', 'gpt-5-6', m.`input_price_per_1m`, m.`output_price_per_1m`,
       m.`cache_read_price_per_1m`, 0,
       'GPT-5.6 Sol [请实测确认] slug 仅见第三方抓取 2026-09，文本通路未验证；价格沿用 gpt-5-3', 0
  FROM `models` m WHERE m.`slug` = 'gpt-5-3'
ON DUPLICATE KEY UPDATE
    `type`                = VALUES(`type`),
    `upstream_model_slug` = VALUES(`upstream_model_slug`),
    `description`         = VALUES(`description`);

INSERT INTO `models`
    (`slug`, `type`, `upstream_model_slug`, `input_price_per_1m`, `output_price_per_1m`,
     `cache_read_price_per_1m`, `image_price_per_call`, `description`, `enabled`)
SELECT 'gpt-5-6-thinking', 'chat', 'gpt-5-6-thinking', m.`input_price_per_1m`, m.`output_price_per_1m`,
       m.`cache_read_price_per_1m`, 0,
       'GPT-5.6 Sol Thinking（仅付费号）[请实测确认] 网页版另发 thinking_effort，本网关不发，缺省是否被接受未验证；价格沿用 gpt-5-4-thinking', 0
  FROM `models` m WHERE m.`slug` = 'gpt-5-4-thinking'
ON DUPLICATE KEY UPDATE
    `type`                = VALUES(`type`),
    `upstream_model_slug` = VALUES(`upstream_model_slug`),
    `description`         = VALUES(`description`);

INSERT INTO `models`
    (`slug`, `type`, `upstream_model_slug`, `input_price_per_1m`, `output_price_per_1m`,
     `cache_read_price_per_1m`, `image_price_per_call`, `description`, `enabled`)
SELECT 'gpt-5-6-t-mini', 'chat', 'gpt-5-6-t-mini', m.`input_price_per_1m`, m.`output_price_per_1m`,
       m.`cache_read_price_per_1m`, 0,
       'GPT-5.6 Luna Thinking [请实测确认] 仅见第三方模型列表；价格沿用 gpt-5-4-t-mini', 0
  FROM `models` m WHERE m.`slug` = 'gpt-5-4-t-mini'
ON DUPLICATE KEY UPDATE
    `type`                = VALUES(`type`),
    `upstream_model_slug` = VALUES(`upstream_model_slug`),
    `description`         = VALUES(`description`);

INSERT INTO `models`
    (`slug`, `type`, `upstream_model_slug`, `input_price_per_1m`, `output_price_per_1m`,
     `cache_read_price_per_1m`, `image_price_per_call`, `description`, `enabled`)
SELECT 'gpt-5-6-mini', 'chat', 'gpt-5-6-mini', m.`input_price_per_1m`, m.`output_price_per_1m`,
       m.`cache_read_price_per_1m`, 0,
       'GPT-5.6 Luna（不思考）[请实测确认] 仅见第三方模型列表；价格沿用 gpt-5-3-mini', 0
  FROM `models` m WHERE m.`slug` = 'gpt-5-3-mini'
ON DUPLICATE KEY UPDATE
    `type`                = VALUES(`type`),
    `upstream_model_slug` = VALUES(`upstream_model_slug`),
    `description`         = VALUES(`description`);

-- +goose Down

-- Down 是有损的:
-- - 第 1 节会把 7 行恢复为 enabled=1,即使迁移前运维已手动禁用过；
-- - 第 3 节只把三个具名图像 slug 改回 gpt-5-3:运维此前手动设成 auto 的也会被改回,
--   而运维自建、原本指向 gpt-5-3 的其它图像行不会被恢复(无从得知是哪些行)。
-- 新增行只禁用不删除:usage_logs 可能软引用这些行。

UPDATE `models` SET `enabled` = 0 WHERE `slug` IN ('gpt-5-6', 'gpt-5-6-thinking', 'gpt-5-6-t-mini', 'gpt-5-6-mini');

UPDATE `models` SET `enabled` = 0 WHERE `slug` IN ('gpt-image-2.5-flare', 'gpt-image-2.5-sunburst', 'gpt-image-1.5');

UPDATE `models` SET `upstream_model_slug` = 'gpt-5-3'
 WHERE `slug` IN ('gpt-image-2', 'gpt-image-1', 'gpt-image-1-mini') AND `upstream_model_slug` = 'auto';

UPDATE `models`
   SET `description` = REPLACE(`description`, ' [请实测确认：2026-09 第三方抓取的网页版模型列表中无此 slug]', '')
 WHERE `slug` IN ('gpt-5', 'gpt-5-3', 'gpt-5-4-thinking', 'gpt-5-mini', 'agent-mode');

UPDATE `models` SET `enabled` = 1, `description` = 'o3 [请实测确认:该 slug 可能已从 ChatGPT 网页版退役]' WHERE `slug` = 'o3';
UPDATE `models` SET `enabled` = 1, `description` = 'GPT-5.1 [请实测确认:该 slug 可能已从 ChatGPT 网页版退役]' WHERE `slug` = 'gpt-5-1';
UPDATE `models` SET `enabled` = 1, `description` = 'GPT-5.2' WHERE `slug` = 'gpt-5-2';
UPDATE `models` SET `enabled` = 1, `description` = 'GPT-5.2 Instant' WHERE `slug` = 'gpt-5-2-instant';
UPDATE `models` SET `enabled` = 1, `description` = 'GPT-5.2 Thinking' WHERE `slug` = 'gpt-5-2-thinking';
UPDATE `models` SET `enabled` = 1, `description` = 'GPT-5.3 Instant' WHERE `slug` = 'gpt-5-3-instant';
UPDATE `models` SET `enabled` = 1, `description` = 'GPT-5 Thinking Mini' WHERE `slug` = 'gpt-5-t-mini';
