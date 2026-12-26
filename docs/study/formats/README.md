# 学习库 JSON 格式 1.0

本文档说明知识库和题库两个 JSON 格式。正式约束以同目录的两份 JSON Schema 为准：

- `knowledge_base.schema.json`：知识库。
- `question_bank.schema.json`：题库。

Schema 使用 JSON Schema Draft-07，数据层使用 Dart `json_schema` 校验同一份 Schema，并额外检查重复 ID、引用完整性和附件字节。样例在 `examples/`，外部 AI 提示词在 `prompts/`。

## 1. 通用规则

- 文件必须是 UTF-8 编码的 JSON，MIME 为 `application/json`；允许单个 UTF-8 BOM。
- 根对象必须包含 `schema_version` 和 `type`。当前只支持 `schema_version: "1.0"`。
- `type` 只能是 `knowledge_base` 或 `question_bank`。版本或类型不符会明确拒绝，不猜测、不静默忽略。
- 正文使用 Markdown，公式使用 LaTeX：行内 `$...$`，独立公式 `$$...$$`。
- **严格模式**：根对象、知识点、试卷、题目、选项、资源、`personal` 及其子对象都不允许未知字段。1.0 不提供“忽略扩展字段”的机制；未来需要扩展时必须提升版本并在导入器中显式处理。
- 字符串字段不写 `null`；没有可选内容时省略该字段。必填文本必须含有非空白字符。
- 空白只含空格的标题、题干、ID 引用等会被拒绝。

### 1.1 ID 规则

- 所有 ID 都是字符串，匹配 `^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$`：ASCII 字母或数字开头，后面可有字母、数字、`.`、`_`、`-`。
- 知识点 ID 在 `knowledge_points` 内唯一；试卷 ID 在 `papers` 内唯一；题目 ID 在 `questions` 内唯一（跨试卷也唯一）。
- AI 生成记录 ID 在整个文件内唯一；同一题目至多有一条 `adopted: true` 的生成记录。
- ID 是跨导入更新的唯一依据，不按标题匹配。ID 不应随重新整理而改变。

### 1.2 安全上限

- 单个导入文件最大 32 MiB（检查原始字节数，超限不解析）。
- 单个附件解码后最大 8 MiB；单文件最多 200 个附件 ID。
- 附件只支持 `image/png`、`image/jpeg`、`image/webp`、`image/gif`、`image/bmp`。附件必须是真实的带填充标准 Base64，文件头必须与 MIME 一致；不支持 PDF、SVG 或可执行内容。
- 这些上限不足以保证内存无限安全；调用方仍应避免一次渲染全部记录。数据层列表接口默认分页并限制单页最大 500 条。

## 2. 知识库 `knowledge_base`

根对象：

| 字段 | 必填 | 类型 | 说明 |
|---|---|---|---|
| `schema_version` | 是 | string | 固定 `"1.0"` |
| `type` | 是 | string | 固定 `"knowledge_base"` |
| `knowledge_points` | 是 | array | 知识点数组；导出空知识库时为 `[]` |
| `assets` | 否 | object | 资源 ID 到 `{mime, data_base64}` 的映射；省略等同 `{}` |

知识点 `knowledge_points[]`：

| 字段 | 必填 | 类型 | 说明 |
|---|---|---|---|
| `id` | 是 | ID 字符串 | 稳定唯一 ID |
| `grade` | 是 | 非空白字符串 | 年级，如 `七年级` |
| `subject` | 是 | 非空白字符串 | 学科，如 `数学` |
| `textbook_version` | 否 | 非空白字符串 | 教材版本，如 `人教版` |
| `volume` | 否 | 非空白字符串 | 册次，如 `上册` |
| `chapter_path` | 否 | 字符串数组 | 有序章节路径；空数组合并为省略 |
| `title` | 是 | 非空白字符串 | 标题 |
| `summary` | 否 | 非空白字符串 | 摘要 |
| `content` | 是 | Markdown/LaTeX 字符串 | 正文；必须含有非空白字符 |
| `keywords` | 否 | 字符串数组 | 关键词；不能有重复项 |
| `difficulty` | 否 | 整数 | 1–5 |
| `prerequisite_ids` | 否 | ID 字符串数组 | 先修知识点；可引用尚未导入的 ID |
| `related_ids` | 否 | ID 字符串数组 | 相关知识点；可引用尚未导入的 ID |
| `asset_ids` | 否 | ID 字符串数组 | 必须引用同文件 `assets` 中存在的 ID |
| `source` | 否 | 非空白字符串 | 来源说明；不要伪造页码 |

说明：

- `prerequisite_ids` 和 `related_ids` 允许暂时指向未导入的知识点。预览会给出 `unresolved_knowledge_point` 警告，导入后详情可能显示“未找到”；之后导入对应知识点时自动解析。这不阻止导入。
- `asset_ids` 引用的资源**必须**存在于同一文件的顶层 `assets`，否则是导入错误。
- 知识库没有 `personal` 字段；第一版学习库不产生知识点级的 AI 或手动数据。

## 3. 题库 `question_bank`

根对象：

| 字段 | 必填 | 类型 | 说明 |
|---|---|---|---|
| `schema_version` | 是 | string | 固定 `"1.0"` |
| `type` | 是 | string | 固定 `"question_bank"` |
| `papers` | 是 | array | 试卷数组；非空题库至少一张试卷；空题库导出可以是 `[]` |
| `questions` | 是 | array | 题目数组；每题的 `paper_id` 必须引用本文件试卷 |
| `assets` | 否 | object | 资源 ID 到 `{mime, data_base64}` 的映射 |

### 3.1 试卷 `papers[]`

| 字段 | 必填 | 类型 | 说明 |
|---|---|---|---|
| `id` | 是 | ID 字符串 | 稳定唯一 ID |
| `title` | 是 | 非空白字符串 | 试卷标题 |
| `grade` | 是 | 非空白字符串 | 年级；用于按年级筛选 |
| `subject` | 是 | 非空白字符串 | 学科；用于按学科筛选 |
| `term` | 否 | 非空白字符串 | 学期/册次 |
| `year` | 否 | 整数 | 年份，至少 1 |
| `exam_type` | 否 | 非空白字符串 | 考试类型，如 `期中` |
| `total_score` | 否 | 数字 | 不小于 0 |
| `duration_minutes` | 否 | 整数 | 不小于 0 |

### 3.2 题目 `questions[]`

| 字段 | 必填 | 类型 | 说明 |
|---|---|---|---|
| `id` | 是 | ID 字符串 | 稳定唯一 ID |
| `paper_id` | 是 | ID 字符串 | 必须等于本文件某张试卷的 `id` |
| `type` | 是 | 枚举 | 见下表 |
| `section` | 否 | 非空白字符串 | 大题名称 |
| `order` | 否 | 整数 | 同一试卷内顺序，至少 0 |
| `stem` | 是 | Markdown/LaTeX 字符串 | 题干，必须含有非空白字符 |
| `options` | 条件必填 | 数组 | 仅选项题使用；至少 2 项，每项 `{label, text}` 均为非空白字符串 |
| `answer` | 否 | 字符串 | 原答案，可为空字符串或省略 |
| `explanation` | 否 | 字符串 | 原解析，可为空字符串或省略 |
| `knowledge_point_ids` | 否 | ID 字符串数组 | 导入时声明的关联；可引用尚未导入的知识点 |
| `difficulty` | 否 | 整数 | 1–5 |
| `score` | 否 | 数字 | 不小于 0 |
| `asset_ids` | 否 | ID 字符串数组 | 每个 ID 必须在同文件 `assets` 中 |
| `personal` | 否 | object | 个人数据，见下文；外部 AI 生成时不要输出 |

`type` 固定枚举：

| 值 | 含义 |
|---|---|
| `single_choice` | 单选题；**必须**有 `options` |
| `multiple_choice` | 多选题；**必须**有 `options` |
| `true_false` | 判断题 |
| `fill_blank` | 填空题 |
| `short_answer` | 简答题 |
| `calculation` | 计算题 |
| `proof` | 证明题 |
| `application` | 应用题 |
| `other` | 其他 |

补充规则：

- 选项标签在同一题目内不能重复。选项数组顺序就是显示顺序。
- 非选择题可以省略 `options`，也可以提供至少 2 个选项（如判断题的“正确/错误”）。提供 `options` 时最少 2 项。
- `answer`、`explanation` 缺失或为空是合法的；缺失时第一版后续可由应用内 AI 生成，并标为 AI 生成，不能伪造为原答案/原解析。
- 题目按 `paper_id` 归入试卷。按年级、学科筛选时使用所属试卷的字段，因此所有可见题目都有年级和学科。
- 空题库是合法导出状态：`papers: []` 且 `questions: []`。只要 `questions` 非空，Schema 就要求 `papers` 至少有一项，导入器也会检查 `paper_id`。

### 3.3 个人数据 `personal`

`personal` 只出现在题目上，可包含：

```json
{
  "links": [
    {
      "knowledge_point_id": "MATH-G7-UP-0103",
      "source": "manual",
      "status": "confirmed",
      "reason": "可选原因",
      "confidence": 0.9,
      "created_at": "2025-03-01T08:00:00Z"
    }
  ],
  "ai_generations": [
    {
      "id": "AI-Q-001-01",
      "model": "example-model",
      "prompt_version": "1",
      "generated_at": "2025-03-02T09:30:00Z",
      "raw_response": "{\"answer\":\"B\"}",
      "answer": "B",
      "explanation_markdown": "解析正文",
      "suggested_links": [
        {
          "knowledge_point_id": "MATH-G7-UP-0201",
          "reason": "考查有理数加法法则",
          "confidence": 0.95
        }
      ],
      "insufficient_basis": false,
      "adopted": true
    }
  ]
}
```

`links[]` 规则：

- 只表示非导入声明的个人关联。`source` 只能是 `manual` 或 `ai`；`status` 只能是 `suggested`、`confirmed`、`ignored`。
- `source: manual` 时 `status` 必须是 `confirmed`；`source: ai` 可以尚未采纳（`suggested`）、已采纳（`confirmed`）或已忽略（`ignored`）。
- 同一题目的 `links` 中知识点 ID 不能重复。`personal.links` 可以与 `knowledge_point_ids` 中的 ID 重叠：此时导入器保留一行个人链接（来源、状态、原因、置信度不变），同时题目的导入声明仍然生效；有效关联按已确认处理，不插入重复行。导出会同时保留声明与个人来源，重新导入可以恢复。
- `created_at` 如果出现，必须是带时区的 RFC 3339 日期时间。导入时可省略，缺少时由导入器赋当前时间；导出时总会包含。
- `reason`、`confidence` 可选；`confidence` 为 0–1 的数字。

`ai_generations[]` 规则：

- 必填字段：`id`、`model`、`prompt_version`、`generated_at`、`raw_response`、`answer`、`explanation_markdown`、`suggested_links`、`insufficient_basis`、`adopted`。
- `generated_at` 必须是带时区的 RFC 3339 日期时间。
- `raw_response`、`answer`、`explanation_markdown` 可以为空字符串，但字段不能缺失。
- `suggested_links` 中每一项必填 `knowledge_point_id`、`reason`、`confidence`；同一生成记录内知识点 ID 不能重复。AI 建议不要求 ID 已存在，但采纳前必须由后续应用层对照本地知识库校验。
- 同一题目至多一条 `adopted: true`。
- **不保存 API Key**。JSON 格式没有密钥字段，未知字段会被拒绝；AI 设置属于后续阶段的安全存储，不属于学习库 JSON。

合并时：

- **全新题目**：接受文件中的 `personal`，恢复链接和生成记录。
- **已存在题目**：`personal` 整个忽略，不覆盖本机已有 AI 解析、AI 建议、手动关联或忽略状态。预览会给出 `existing_personal_preserved` 警告。
- 文件里的 `knowledge_point_ids` 是内容字段：按 ID 更新声明关联；不再出现在新声明中的旧**导入**关联会在同一事务中移除，个人（manual/AI）关联行不受影响。本机已有的个人链接、AI 建议不会被改写。导入器不会因为文件未出现某个题目/知识点/试卷/附件 ID 而删除对应本地记录。

## 4. 附件 `assets`

```json
{
  "assets": {
    "IMG-001": {
      "mime": "image/png",
      "data_base64": "iVBORw0KGgo..."
    }
  }
}
```

- `assets` 的键是资源 ID，匹配通用 ID 规则。
- 每个值只能有 `mime` 和 `data_base64`。
- `data_base64` 必须带标准填充，不能含换行、空格或使用 URL-safe 字母表。
- 解码后校验：非空、不超过 8 MiB、文件头与 MIME 匹配。校验失败是致命错误，绝不静默丢弃图片。
- 文本和公式优先于图片。第一版不做 OCR、PDF 解析或题图理解。
- 导入时内容写到独立附件目录，文件名由 SHA-256 决定；不同 ID 指向相同字节时共用同一个本地内容文件，避免重复存储。数据库 `study_assets` 记录资源 ID、MIME、SHA-256、字节数和相对路径。
- 导出会从本地文件读回并校验 SHA-256 和大小，再重新嵌入 Base64。文件缺失或损坏时导出明确失败，不静默丢图。
- 删掉题目的 `asset_ids` 不会自动删除附件记录（第一版无导入即删除）；因此导出仍可能包含未被引用的资源。

## 5. 预览、写入与合并规则

1. **先完整解析，再预览**：读取原始字节 → 大小检查 → UTF-8 解码 → JSON 语法解析 → 版本/类型判定 → Schema 校验 → 语义校验 → 比较本地数据库生成预览。解析阶段不写任何文件或数据库。
2. 预览包含：文件类型、各实体总数、新增数、更新数、未知引用数、错误列表、警告列表。错误的 `path` 是形如 `$.questions[3].options` 的 JSONPath；`code` 是稳定的机器可读原因，`message` 是中文说明。
3. 脏数据/格式错误不生成可导入计划。只有 `valid: true`、`errors` 为空的计划才能 `apply`，否则抛出 `StudyImportException`。
4. 写入流程：先在附件目录完整写临时文件并原子改名为内容寻址文件；再打开 SQLite 事务，依次更新附件、知识点/试卷/题目、导入关联、个人数据和 AI 记录。**任何数据库异常都会回滚整个事务**，并清理本次新建且未被引用的附件文件。数据库里不会出现半份导入。
5. 按 ID 更新，不按标题。同一类对象重复 ID 是错误；与本地已有 ID 相同则更新该记录的**内容字段**。
6. 不删除：文件里缺少某个 ID，不代表删除本地记录。第一版不实现“导入即删除”。
7. 已存在题目保留全部本机个人数据。`knowledge_point_ids` 是内容字段：新声明中缺少的旧 `source=imported` 行会被删除；新声明的 ID 若没有关联行则插入导入行。若同一 ID 已存在 manual/AI 行，则保留该个人行且不重复插入（声明仍生效，导出同时保留两者，重新导入可恢复）；手动/AI 行永远不因更新声明被删除。
8. 全新题目的可选 `personal` 会恢复。新题目的导入声明和 `personal.links` 写入 `question_kp_links`，同一知识点只保留一行：若个人链接与导入声明重叠，保留个人行（来源/状态等），声明仍写入题目内容；`personal.ai_generations` 写入 `ai_generations`，不保存任何 API Key。预览的新增链接数是声明与个人链接的并集数量。
9. 重复导入同一文件是幂等的：已存在且内容相同的行不重写、不更新 `updated_at`；不会新增重复链接或 AI 记录；再次导出的 JSON 字节不变。
10. 未知知识点引用（`knowledge_point_ids`、`prerequisite_ids`、`related_ids`，以及全新题目的 `personal.links`）只是警告。需要引用已导入 ID 的 `paper_id`、`asset_ids` 是致命错误。
11. 预览是数据库快照；确认后应用计划仍以事务内的实际数据库状态为准。单用户场景下若预览后数据发生变化，调用方可以重新预览。

## 6. 导出与稳定顺序

- 导出是格式化 UTF-8 JSON（2 空格缩进，末尾换行）。数据在内存中完整生成后才交给文件保存流程，避免写出半份文件。
- 数组稳定排序：
  - `knowledge_points`、`papers` 按 `id`；
  - `questions` 按 `paper_id`，再按 `order`（缺失排最后），再按 `id`；
  - `assets` 的键按 ID 排序；
  - `personal.links` 按知识点 ID；`ai_generations` 按 `generated_at`、`id`；`suggested_links` 按知识点 ID、原因；
  - ID 引用集合 `prerequisite_ids`、`related_ids`、`asset_ids`、`knowledge_point_ids` 在导出时排序并去重。
- 有意义顺序的数组不重排：`chapter_path`、`keywords`、`options`、题目的 `order`。
- 可选标量为 `null`/缺失时省略；空的可选数组（章节、关键词、ID 引用、选项、`personal`）省略；`assets` 始终输出（可以是 `{}`）。
- 因此“导出 → 清空 → 导入 → 再导出”应字节一致；测试覆盖知识库、题库、个人链接、AI 记录和附件。

## 7. Schema 之外必须做的语义检查

JSON Schema 已能对 `keywords`、ID 引用数组和 AI 建议链接使用 `uniqueItems`。它不能检查对象数组内的重复记录 ID、选项标签重复、跨对象引用或附件字节，导入器额外检查并定位到 JSONPath：

| 错误码 | 含义 | 示例路径 |
|---|---|---|
| `duplicate_id` | 知识点/试卷/题目 ID 重复 | `$.questions[1].id` |
| `unknown_paper` | 题目的 `paper_id` 不存在 | `$.questions[0].paper_id` |
| `unknown_asset` | `asset_ids` 引用了不存在的资源 | `$.questions[0].asset_ids[0]` |
| `duplicate_option_label` | 同题选项标签重复 | `$.questions[0].options[1].label` |
| `invalid_base64` | 不是规范 Base64 | `$.assets["IMG-1"].data_base64` |
| `asset_too_large` | 附件超过 8 MiB | `$.assets["IMG-1"].data_base64` |
| `asset_mime_mismatch` | 文件头与 MIME 不一致 | `$.assets["IMG-1"].data_base64` |
| `duplicate_personal_link` | 同一题 `personal.links` 中知识点重复 | `$.questions[0].personal.links[1].knowledge_point_id` |
| `duplicate_ai_generation_id` | AI 生成记录 ID 文件内重复或已被本机使用 | `$.questions[0].personal.ai_generations[0].id` |
| `duplicate_ai_suggested_link` | 同一次 AI 生成记录内知识点重复 | `$.questions[0].personal.ai_generations[0].suggested_links[1].knowledge_point_id` |
| `multiple_adopted_ai_generations` | 同一题多条 `adopted: true` | `$.questions[0].personal.ai_generations` |
| `invalid_datetime` | 日期时间不是带时区的 RFC 3339 | `$.questions[0].personal.links[0].created_at` |

Schema 层错误包括：`json_syntax_error`、`invalid_utf8`、`empty_file`、`file_too_large`、`unsupported_schema_version`、`unsupported_document_type`、`root_not_object`、`missing_required_field`、`unknown_field`、`schema_violation`。

## 8. 合法与非法样例

| 文件 | 预期结果 | 关键位置 |
|---|---|---|
| `examples/valid-knowledge-base.json` | 合法 | 两个知识点、LaTeX、前后置引用 |
| `examples/valid-question-bank.json` | 合法 | 两种题型、PNG 题图、个人链接、AI 记录 |
| `examples/invalid-syntax.json` | JSON 语法错误 | `$` |
| `examples/invalid-missing-required.json` | Schema 拒绝，缺必填 `title` | `$.knowledge_points[0].title` |
| `examples/invalid-wrong-type.json` | Schema 拒绝，`difficulty` 应为整数 | `$.knowledge_points[0].difficulty` |
| `examples/invalid-enum.json` | Schema 拒绝，`essay` 不在题型枚举 | `$.questions[0].type` |
| `examples/invalid-duplicate-id.json` | 语义拒绝，题目 ID 重复 | `$.questions[1].id` |
| `examples/invalid-question-missing-options.json` | Schema 拒绝，选择题缺选项 | `$.questions[0].options` |
| `examples/invalid-unknown-paper.json` | 语义拒绝 | `$.questions[0].paper_id` |
| `examples/invalid-unknown-asset.json` | 语义拒绝 | `$.questions[0].asset_ids[0]` |
| `examples/invalid-duplicate-option-labels.json` | 语义拒绝 | `$.questions[0].options[1].label` |
| `examples/invalid-asset-mime-mismatch.json` | 语义拒绝，PNG 字节声明成 JPEG | `$.assets["IMG-NUMBER-LINE-01"].data_base64` |
| `examples/invalid-bad-base64.json` | Schema 拒绝，非 Base64 字符 | `$.assets["IMG-NUMBER-LINE-01"].data_base64` |
| `examples/invalid-unknown-schema-version.json` | 版本检查拒绝 | `$.schema_version` |

## 9. 版本规则

- 1.0 是当前唯一支持的版本；`schema_version` 缺失由 Schema 报错，其他值一律 `unsupported_schema_version`。
- 未来若增加可选或必填字段、改变枚举/语义/合并规则，必须提升 `schema_version`，不能悄悄放宽当前 Schema 或猜测未知版本。
- 数据库使用独立版本号 `PRAGMA user_version = 3`，并通过 `StudyMigrations` 注册版本迁移（v2 新增 `study_note_links` 笔记关联表；v3 新增 `study_key_knowledge_points` 本机重点标记表，仅内部持久化，不改变 JSON Schema 1.0）；数据库版本与 JSON Schema 版本相互独立。

## 10. 外部 AI 提示词

- `prompts/generate-knowledge-base.md`：把原始资料整理为知识库 JSON。
- `prompts/generate-question-bank.md`：把试卷/题目资料整理为题库 JSON。

两份提示词都要求只输出 JSON、不使用 Markdown 代码块、包含完整字段规范与两个简短示例、保留旧 ID、不伪造答案/解析/来源、不确定的知识点关联留空或只引用已有 ID，并说明 Markdown 与 LaTeX 约定。它们只用于外部 AI 生成可导入文件，**不是**后续应用内 AI 分析题目的提示词，也不包含 AI 设置或 API 调用逻辑。
