# 个人词典、替换规则与 Snippet 引擎设计（PERSONAL_VOCABULARY.md）

> 借鉴 Dragon Professional、Aqua Voice 与 Wispr Flow：打造**可解释、带上下文约束、用户显式确认、支持 JSON 跨设备迁移**的本地个人词库引擎。

---

## 1. 个人词典数据结构（`VocabularyEntry`）

每个词条不再是纯字符串，而是带有读音、别名、大小写、场景和上下文条件的结构化记录：

```json
{
  "id": "voc-001",
  "canonical": "Qwen3-ASR",
  "phoneticReadings": ["q wen", "千问", "通义千问asr", "qwen 3 asr"],
  "aliases": ["Qwen3ASR", "qwen3 asr"],
  "abbreviations": ["Q3ASR"],
  "casePolicy": "exact",
  "scenes": ["technical", "coding", "document"],
  "appBundleIds": [],
  "contextKeywords": ["模型", "语音", "识别", "MLX", "ASR"],
  "priority": 90,
  "autoReplace": true,
  "requireWordBoundary": true
}
```

### 1.1 上下文消歧原则（禁止无条件拼音误替换）
- **高风险短词/音近词**（如 “博瑞” → “博瑞医药”，“艾斯克斯” → “ASX”）：必须配置 `contextKeywords` 或 `scenes` / `appBundleIds`；仅当上下文（当前窗口标题、应用类型、同句其他词或最近 2 句历史）命中条件时才触发替换。
- **低风险专有技术词**（如 “配森” → “Python”，“杰森” → “JSON”，“库伯内提斯” → “Kubernetes”）：在 `technical` / `coding` / `general` 场景允许 `autoReplace: true`，但仍需遵守字面保护区间（引号内、URL、文件路径中不替换）。

---

## 2. 固定替换规则（`ReplacementRule`）

支持 6 维可组合条件，所有规则在界面中均可单条启停并查看命中原因：
1. **匹配模式**：完全匹配 (`exact`) / 忽略大小写 (`caseInsensitive`) / 拼音或别名匹配 (`phoneticAlias`)。
2. **词边界约束**：英文/数字词强制 `\b` 边界（防止 `go` 误替换 `google` 内部子串）。
3. **场景条件**：仅在指定 `Mode`（如 `coding`、`email`）生效。
4. **应用条件**：仅在指定 App（如 `Xcode`、`Cursor`、`Slack`）生效。
5. **上下文条件**：需同时出现/排除指定关键词。
6. **冲突消解**：按 `priority` 降序 + 最长匹配优先（Longest Match First），单次扫描不递归套娃。

---

## 3. Snippet 语音快捷模板系统

允许用户定义短语音触发词展开为完整格式化模板，支持内置动态变量：

```json
{
  "id": "snip-meeting",
  "triggerPhrases": ["插入会议模板", "会议纪要模板"],
  "scenes": ["document", "chat", "email"],
  "template": "会议主题：\n参会人员：\n讨论事项：\n决策：\n后续行动：\n日期：{{date:yyyy-MM-dd}}",
  "requireExactUtterance": true
}
```
- **防误触发设计**：默认 `requireExactUtterance: true`（整句匹配触发词才展开），避免用户在长句中随口提到“我觉得插入会议模板不错”时意外展开整段模板。
- **支持变量**：`{{date}}`、`{{time}}`、`{{clipboard}}`（经安全过滤，跳过密码管理器内容）、`{{selected}}`（当前选中文本）。

---

## 4. 词典管理与隐私边界

- **GUI 管理**：支持按场景筛选、搜索、实时试测匹配效果（输入一段测试文本高亮显示命中了哪条规则）。
- **导入导出与跨设备迁移**：单一标准版本化 JSON (`voiceinput-vocab-v2.json`)，方便在 macOS 与 Windows 间手动导入导出或放入用户自选云盘。
- **纠错建议（非静默写入）**：当用户在浮窗/目标应用中手动修改了刚落字的词，系统可弱提示“是否将 `xxx → yyy` 加入个人词典？”，**仅在用户明确点击确认后保存，绝不未经允许把所有听写内容静默写入词库**。
