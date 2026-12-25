---
name: speckit-specify
description: Create or update the feature specification from a natural language feature description.
compatibility: Requires spec-kit project structure with .specify/ directory
metadata:
  author: github-spec-kit
  source: project-custom:.composed/speckit.specify.md
  version: 0.36.1
---

## User Input

```text
$ARGUMENTS
```

You **MUST** consider the user input before proceeding (if not empty).

## Pre-Execution Checks

**Check for extension hooks (before specification)**:
- Check if `.specify/extensions.yml` exists in the project root.
- If it exists, read it and look for entries under the `hooks.before_specify` key
- If the YAML cannot be parsed or is invalid, do not skip silently: tell the user that `.specify/extensions.yml` could not be read (include the parser error) and that no hooks were checked, including any mandatory (`optional: false`) hooks registered there, then continue normally
- Filter out hooks where `enabled` is explicitly `false`. Treat hooks without an `enabled` field as enabled by default.
- For each remaining hook, do **not** attempt to interpret or evaluate hook `condition` expressions:
  - If the hook has no `condition` field, or it is null/empty, treat the hook as executable
  - If the hook defines a non-empty `condition`, skip the hook and leave condition evaluation to the HookExecutor implementation
- When constructing command invocations from hook command names, replace dots (`.`) with hyphens (`-`). For example, `speckit.git.commit` → `$speckit-git-commit`.
- For each executable hook, output the following based on its `optional` flag:
  - **Optional hook** (`optional: true`):
    ```
    ## Extension Hooks

    **Optional Pre-Hook**: {extension}
    Command: `/{command}`
    Description: {description}

    Prompt: {prompt}
    To execute: `/{command}`
    ```
  - **Mandatory hook** (`optional: false`):
    ```
    ## Extension Hooks

    **Automatic Pre-Hook**: {extension}
    Executing: `/{command}`
    EXECUTE_COMMAND: {command}

    Wait for the result of the hook command before proceeding to the Outline.
    ```
    After emitting the block above you MUST actually invoke the hook and wait for it to finish before continuing. Run it the same way you would run the command yourself in this agent/session (the invocation may differ from the literal `{command}` id shown above, e.g. a skills-mode agent runs it as `/skill:speckit-...` or `$speckit-...`). Emitting the block alone does not run the hook.
- If no hooks are registered or `.specify/extensions.yml` does not exist, skip silently

## Outline

The text the user typed after `$speckit-specify` in the triggering message **is** the feature description. Assume you always have it available in this conversation even if `$ARGUMENTS` appears literally below. Do not ask the user to repeat it unless they provided an empty command.

Given that feature description, do this:

1. **Generate a concise short name** (2-4 words) for the feature:
   - Analyze the feature description and extract the most meaningful keywords
   - Create a 2-4 word short name that captures the essence of the feature
   - Use action-noun format when possible (e.g., "add-user-auth", "fix-payment-bug")
   - Preserve technical terms and acronyms (OAuth2, API, JWT, etc.)
   - Keep it concise but descriptive enough to understand the feature at a glance
   - Examples:
     - "I want to add user authentication" → "user-auth"
     - "Implement OAuth2 integration for the API" → "oauth2-api-integration"
     - "Create a dashboard for analytics" → "analytics-dashboard"
     - "Fix payment processing timeout bug" → "fix-payment-timeout"

2. **Branch creation** (optional, via hook):

   If a `before_specify` hook ran successfully in the Pre-Execution Checks above, it will have created/switched to a git branch and output JSON containing `BRANCH_NAME` and `FEATURE_NUM`. Note these values for reference, but the branch name does **not** dictate the spec directory name.

   If the user explicitly provided `GIT_BRANCH_NAME`, pass it through to the hook so the branch script uses the exact value as the branch name (bypassing all prefix/suffix generation).

3. **Create the spec feature directory**:

   Specs live under the default `specs/` directory unless the user explicitly provides `SPECIFY_FEATURE_DIRECTORY`.

   **Resolution order for `SPECIFY_FEATURE_DIRECTORY`**:
   1. If the user explicitly provided `SPECIFY_FEATURE_DIRECTORY` (e.g., via environment variable, argument, or configuration), use it as-is
   2. Otherwise, auto-generate it under `specs/`:
      - Check `.specify/init-options.json` for `feature_numbering` (preferred) or `branch_numbering` (deprecated, migration only — will be removed in a future release)
      - If `"timestamp"`: prefix is `YYYYMMDD-HHMMSS` (current timestamp)
      - If `"sequential"` or absent: prefix is `NNN` (next available 3-digit number after scanning existing directories in `specs/`)
      - Construct the directory name: `<prefix>-<short-name>` (e.g., `003-user-auth` or `20260319-143022-user-auth`)
      - Set `SPECIFY_FEATURE_DIRECTORY` to `specs/<directory-name>`
      - If `branch_numbering` was used (and `feature_numbering` was absent), emit a one-line warning: "⚠️ `branch_numbering` in init-options.json is deprecated. Rename to `feature_numbering`."

   **Create the directory and spec file**:
   - Run `.specify/scripts/powershell/resolve-template.ps1 spec-template -Json` from the repository root and parse `TEMPLATE_CONTENT` as the active `spec-template`. The shared resolver composes project overrides, preset layers, and extension layers over the core template, including `append`, `prepend`, and `wrap` strategies. If it fails, stop and report the resolution error; do not continue with only one contributing template layer.
   - `mkdir -p SPECIFY_FEATURE_DIRECTORY`
   - Write `TEMPLATE_CONTENT` to `SPECIFY_FEATURE_DIRECTORY/spec.md` as the starting point. Do not copy a template file from disk instead: when a preset composes `spec-template`, no single file holds the full template.
   - Set `SPEC_FILE` to `SPECIFY_FEATURE_DIRECTORY/spec.md`
   - Persist the resolved path to `.specify/feature.json`:
     ```json
     {
       "feature_directory": "<resolved feature dir>"
     }
     ```
     Write the actual resolved directory path value (for example, `specs/003-user-auth`), not the literal string `SPECIFY_FEATURE_DIRECTORY`.
     This allows downstream commands (`$speckit-plan`, `$speckit-tasks`, etc.) to locate the feature directory without relying on git branch name conventions.

   **IMPORTANT**:
   - You must only create one feature per `$speckit-specify` invocation
   - The spec directory name and the git branch name are independent — they may be the same but that is the user's choice
   - The spec directory and file are always created by this command, never by the hook

4. Use `TEMPLATE_CONTENT` to understand required sections.

5. **IF EXISTS**: Load `.specify/memory/constitution.md` for project principles and governance constraints.

6. Follow this execution flow:
    1. Parse user description from arguments
       If empty: ERROR "No feature description provided"
    2. Extract key concepts from description
       Identify: actors, actions, data, constraints
    3. For unclear aspects:
       - Make informed guesses based on context and industry standards
       - Only mark with [NEEDS CLARIFICATION: specific question] if:
         - The choice significantly impacts feature scope or user experience
         - Multiple reasonable interpretations exist with different implications
         - No reasonable default exists
       - **LIMIT: Maximum 3 [NEEDS CLARIFICATION] markers total**
       - Prioritize clarifications by impact: scope > security/privacy > user experience > technical details
    4. Fill User Scenarios & Testing section
       If no clear user flow: ERROR "Cannot determine user scenarios"
    5. Generate Functional Requirements
       Each requirement must be testable
       Use reasonable defaults for unspecified details (document assumptions in Assumptions section)
    6. Define Success Criteria
       Create measurable, technology-agnostic outcomes
       Include both quantitative metrics (time, performance, volume) and qualitative measures (user satisfaction, task completion)
       Each criterion must be verifiable without implementation details
    7. Identify Key Entities (if data involved)
    8. Return: SUCCESS (spec ready for planning)

7. Write the specification to SPEC_FILE using the template structure, replacing placeholders with concrete details derived from the feature description (arguments) while preserving section order and headings.

8. **Specification Quality Validation**: After writing the initial spec, validate it against quality criteria:

   a. **Create Spec Quality Checklist**: Generate a checklist file at `SPECIFY_FEATURE_DIRECTORY/checklists/requirements.md` using the checklist template structure with these validation items:

      ```markdown
      # Specification Quality Checklist: [FEATURE NAME]

      **Purpose**: Validate specification completeness and quality before proceeding to planning
      **Created**: [DATE]
      **Feature**: [Link to spec.md]

      ## Content Quality

      - [ ] No implementation details (languages, frameworks, APIs)
      - [ ] Focused on user value and business needs
      - [ ] Written for non-technical stakeholders
      - [ ] All mandatory sections completed

      ## Requirement Completeness

      - [ ] No [NEEDS CLARIFICATION] markers remain
      - [ ] Requirements are testable and unambiguous
      - [ ] Success criteria are measurable
      - [ ] Success criteria are technology-agnostic (no implementation details)
      - [ ] All acceptance scenarios are defined
      - [ ] Edge cases are identified
      - [ ] Scope is clearly bounded
      - [ ] Dependencies and assumptions identified

      ## Feature Readiness

      - [ ] All functional requirements have clear acceptance criteria
      - [ ] User scenarios cover primary flows
      - [ ] Feature meets measurable outcomes defined in Success Criteria
      - [ ] No implementation details leak into specification

      ## Notes

      - Items marked incomplete require spec updates before `$speckit-clarify` or `$speckit-plan`
      ```

   b. **Run Validation Check**: Review the spec against each checklist item:
      - For each item, determine if it passes or fails
      - Document specific issues found (quote relevant spec sections)

   c. **Handle Validation Results**:

      - **If all items pass**: Mark checklist complete and proceed to the Mandatory Post-Execution Hooks section

      - **If items fail (excluding [NEEDS CLARIFICATION])**:
        1. List the failing items and specific issues
        2. Update the spec to address each issue
        3. Re-run validation until all items pass (max 3 iterations)
        4. If still failing after 3 iterations, document remaining issues in checklist notes and warn user

      - **If [NEEDS CLARIFICATION] markers remain**:
        1. Extract all [NEEDS CLARIFICATION: ...] markers from the spec
        2. **LIMIT CHECK**: If more than 3 markers exist, keep only the 3 most critical (by scope/security/UX impact) and make informed guesses for the rest
        3. For each clarification needed (max 3), present options to user in this format:

           ```markdown
           ## Question [N]: [Topic]

           **Context**: [Quote relevant spec section]

           **What we need to know**: [Specific question from NEEDS CLARIFICATION marker]

           **Suggested Answers**:

           | Option | Answer | Implications |
           |--------|--------|--------------|
           | A      | [First suggested answer] | [What this means for the feature] |
           | B      | [Second suggested answer] | [What this means for the feature] |
           | C      | [Third suggested answer] | [What this means for the feature] |
           | Custom | Provide your own answer | [Explain how to provide custom input] |

           **Your choice**: _[Wait for user response]_
           ```

        4. **CRITICAL - Table Formatting**: Ensure markdown tables are properly formatted:
           - Use consistent spacing with pipes aligned
           - Each cell should have spaces around content: `| Content |` not `|Content|`
           - Header separator must have at least 3 dashes: `|--------|`
           - Test that the table renders correctly in markdown preview
        5. Number questions sequentially (Q1, Q2, Q3 - max 3 total)
        6. Present all questions together before waiting for responses
        7. Wait for user to respond with their choices for all questions (e.g., "Q1: A, Q2: Custom - [details], Q3: B")
        8. Update the spec by replacing each [NEEDS CLARIFICATION] marker with the user's selected or provided answer
        9. Re-run validation after all clarifications are resolved

   d. **Update Checklist**: After each validation iteration, update the checklist file with current pass/fail status

## Mandatory Post-Execution Hooks

**You MUST complete this section before reporting completion to the user.**

Check if `.specify/extensions.yml` exists in the project root.
- If it does not exist, or no hooks are registered under `hooks.after_specify`, skip to the Completion Report.
- If it exists, read it and look for entries under the `hooks.after_specify` key.
- If the YAML cannot be parsed or is invalid, do not skip silently: tell the user that `.specify/extensions.yml` could not be read (include the parser error) and that no hooks were checked, including any mandatory (`optional: false`) hooks registered there, then continue to the Completion Report.
- Filter out hooks where `enabled` is explicitly `false`. Treat hooks without an `enabled` field as enabled by default.
- For each remaining hook, do **not** attempt to interpret or evaluate hook `condition` expressions:
  - If the hook has no `condition` field, or it is null/empty, treat the hook as executable
  - If the hook defines a non-empty `condition`, skip the hook and leave condition evaluation to the HookExecutor implementation
- When constructing command invocations from hook command names, replace dots (`.`) with hyphens (`-`). For example, `speckit.git.commit` → `$speckit-git-commit`.
- For each executable hook, output the following based on its `optional` flag:
  - **Mandatory hook** (`optional: false`) — **You MUST emit `EXECUTE_COMMAND:` for each mandatory hook**:
    ```
    ## Extension Hooks

    **Automatic Hook**: {extension}
    Executing: `/{command}`
    EXECUTE_COMMAND: {command}
    ```
    After emitting the block above you MUST actually invoke the hook and wait for it to finish before continuing. Run it the same way you would run the command yourself in this agent/session (the invocation may differ from the literal `{command}` id shown above, e.g. a skills-mode agent runs it as `/skill:speckit-...` or `$speckit-...`). Emitting the block alone does not run the hook.
  - **Optional hook** (`optional: true`):
    ```
    ## Extension Hooks

    **Optional Hook**: {extension}
    Command: `/{command}`
    Description: {description}

    Prompt: {prompt}
    To execute: `/{command}`
    ```

## Completion Report

Report completion to the user with:
- `SPECIFY_FEATURE_DIRECTORY` — the feature directory path
- `SPEC_FILE` — the spec file path
- Checklist results summary
- Readiness for the next phase (`$speckit-clarify` or `$speckit-plan`)

**NOTE:** Branch creation is handled by the `before_specify` hook (git extension). Spec directory and file creation are always handled by this core command.

## Quick Guidelines

- Focus on **WHAT** users need and **WHY**.
- Avoid HOW to implement (no tech stack, APIs, code structure).
- Written for business stakeholders, not developers.
- DO NOT create any checklists that are embedded in the spec. That will be a separate command.

### Section Requirements

- **Mandatory sections**: Must be completed for every feature
- **Optional sections**: Include only when relevant to the feature
- When a section doesn't apply, remove it entirely (don't leave as "N/A")

### For AI Generation

When creating this spec from a user prompt:

1. **Make informed guesses**: Use context, industry standards, and common patterns to fill gaps
2. **Document assumptions**: Record reasonable defaults in the Assumptions section
3. **Limit clarifications**: Maximum 3 [NEEDS CLARIFICATION] markers - use only for critical decisions that:
   - Significantly impact feature scope or user experience
   - Have multiple reasonable interpretations with different implications
   - Lack any reasonable default
4. **Prioritize clarifications**: scope > security/privacy > user experience > technical details
5. **Think like a tester**: Every vague requirement should fail the "testable and unambiguous" checklist item
6. **Common areas needing clarification** (only if no reasonable default exists):
   - Feature scope and boundaries (include/exclude specific use cases)
   - User types and permissions (if multiple conflicting interpretations possible)
   - Security/compliance requirements (when legally/financially significant)

**Examples of reasonable defaults** (don't ask about these):

- Data retention: Industry-standard practices for the domain
- Performance targets: Standard web/mobile app expectations unless specified
- Error handling: User-friendly messages with appropriate fallbacks
- Authentication method: Standard session-based or OAuth2 for web apps
- Integration patterns: Use project-appropriate patterns (REST/GraphQL for web services, function calls for libraries, CLI args for tools, etc.)

### Success Criteria Guidelines

Success criteria must be:

1. **Measurable**: Include specific metrics (time, percentage, count, rate)
2. **Technology-agnostic**: No mention of frameworks, languages, databases, or tools
3. **User-focused**: Describe outcomes from user/business perspective, not system internals
4. **Verifiable**: Can be tested/validated without knowing implementation details

**Good examples**:

- "Users can complete checkout in under 3 minutes"
- "System supports 10,000 concurrent users"
- "95% of searches return results in under 1 second"
- "Task completion rate improves by 40%"

**Bad examples** (implementation-focused):

- "API response time is under 200ms" (too technical, use "Users see results instantly")
- "Database can handle 1000 TPS" (implementation detail, use user-facing metric)
- "React components render efficiently" (framework-specific)
- "Redis cache hit rate above 80%" (technology-specific)

## Done When

- [ ] Specification written to `SPEC_FILE` and validated against quality checklist
- [ ] Extension hooks dispatched or skipped according to the rules in Mandatory Post-Execution Hooks above
- [ ] Completion reported to user with feature directory, spec file path, and checklist results


## 担当 PJ の成果物 — 概要業務フロー図

既存仕様の更新を依頼された場合は、本文の手順3で対象の既存仕様フォルダを `SPECIFY_FEATURE_DIRECTORY` として使う。図面の更新先も同じフォルダとする。

仕様書の初稿または更新内容を作成した後、図を描く前に「業務一覧の記述ルール」に従って対象業務と業務 ID を確定する。既存の業務一覧を参照し、業務名と ID の対応を概要業務フロー図・業務フロー図・業務一覧で共用する。`hooks.after_specify` の確認と完了報告の前に以下を実施する。

1. `SPEC_FILE` と同じフォルダの `概要業務フロー図.drawio` を成果物とする。初回のみ、プロジェクトルートの `.specify/presets/project-custom/assets/business-flow-overview.drawio` を成果物パスへコピーする。既存の図面は業務 ID の対応と変更対象の差分を反映し、既存の配置と手修正を引き継ぐ。編集は成果物側で行う。
2. ユーザー入力、現在の仕様書、確定した確認結果を根拠に、主要業務と主な入出力を図示する。未確認の接続先、実施頻度、情報名は推測せず、レビューに必要なものを仕様書の要確認事項に記載する。
3. `spec.md` の「概要業務フロー図」節から `[概要業務フロー図](概要業務フロー図.drawio)` で参照する。既存仕様の更新で節がなければ追加する。すでにリンクがあればその箇所を使用する。
4. 完了前に、成果物を XML として解析できること、セル ID が一意であること、各業務データの矢印が存在する始点・終点を参照すること、仕様書のリンク先に図面があることを確認する。内容の確認では、仕様と矢印の方向・ラベルが一致し、図の要素と凡例を判別できることを確認する。図面パスと確認結果を完了報告に含め、確認できなかった項目があれば明記する。

### 図の記述ルール

| 要素 | 表記 |
| --- | --- |
| システム化対象 | 枠で対象範囲を明示する。凡例は同じページに置く |
| アクター・外部システム | 枠外の矩形に役割・組織・システムの名称を記載する |
| 業務 | 枠内の楕円の1行目に業務 ID（例 `Biz-01`）、2行目に業務名を記載する。実施頻度が確認済みなら3行目に括弧付きで記載する |
| データストア | 枠内の二本線に業務上の情報名を記載し、関係する業務の近くに配置する |
| データの流れ | 業務とアクター・外部システム、業務とデータストア、または業務同士を片方向の矢印で接続する。矢印の始点は送信元、終点は受信先とし、流れる情報の名前を付ける |

- 依頼と結果、保存と参照は、対応する向きの矢印をそれぞれ描く。
- 図形には凡例と同じ図形スタイルを使う。図形・矢印・ラベルは draw.io 上で編集できるセルとして配置する。
- 矢印やラベルが重ならないように配置する。交差を避けにくい場合は、どの業務や関係者につながるかを追えるように間隔を確保する。
- 概要図は主要業務と主な入出力までとし、詳細手順や例外分岐は詳細な業務フロー図で扱う。
- 見出し、ラベル、説明は Constitution に沿って日本語で記載し、仕様書と用語を揃える。

## 担当 PJ の成果物 — 業務フロー図

概要業務フロー図を作成または更新した後、`hooks.after_specify` の確認と完了報告の前に、業務フロー図も作成または更新する。

1. 成果物は `SPEC_FILE` と同じフォルダの `業務フロー図.drawio` とする。初回はプロジェクトルートの `.specify/presets/project-custom/assets/business-flow-detail.drawio` をコピーする。既存の図面は差分を反映し、変更対象外のページ、配置、手修正を保持する。
2. 対象機能に関わる主要業務ごとに1ページを用意する。ページ名と図の見出しは、概要業務フロー図と同じ業務 ID・業務名を用いて「Biz-01 ツアー予約業務」の形式で記載する。必要に応じてひな型のページを複製し、レーン名を実際の担当に置き換え、未使用レーンを除く。ひな型の凡例は各ページに残す。
3. ユーザー入力、仕様書、確認結果を根拠に、開始のきっかけ、手順、判断条件、終了状態を描く。概要業務フロー図のデータ矢印から手順や分岐を推定しない。未確定の担当や条件は `spec.md` の要確認事項に記載する。
4. `spec.md` の「業務フロー図」節から `[業務フロー図](業務フロー図.drawio)` で参照する。既存仕様の更新では、節がなければ追加し、既存のリンクは重複させない。
5. 完了前に、図面の XML が解析できること、ページ・セルの ID がそれぞれ一意であること、手順の矢印が存在するセル同士を接続すること、ページ名・見出しの業務 ID と業務名が概要図の業務に対応すること、相対リンクが有効であることを確認する。各ページで開始から終了、差戻し先、または別の手順への合流までたどり、判断の出口に条件があることを確認する。図面パスと確認結果を完了報告に含める。

### 業務フロー図の記述ルール

| 要素 | 表記 |
| --- | --- |
| 担当 | 担当者・組織・システムごとに縦のレーンを設け、担当名を列の上端に表示する。人が画面を操作する手順はその人のレーン、自動処理はシステムのレーンに置く |
| 開始・終了 | 角丸の図形に、開始のきっかけまたは終了時の状態を書く |
| 作業 | 実施する担当のレーンに矩形を置き、対象と動作を書く |
| 判断 | ひし形に判断事項を書き、出口に具体的な業務条件を書く |
| 手順・引き継ぎ | 実線の矢印で手順の順序を示す。レーンをまたぐ引き継ぎでは、必要に応じて渡す情報を矢印に注記する |

- 正常系は原則として上から下へ進める。差戻し・再試行・中断は確認済みの条件と戻り先または終了状態を示す。
- 図形と接続線は draw.io で個別に編集できるセルにする。矢印や条件ラベルの重なりを避ける。
- 図中の用語は仕様書・概要業務フロー図と揃え、Constitution に沿って日本語で記載する。

## 担当 PJ の成果物 — 業務一覧

概要業務フロー図と業務フロー図を作成または更新した後、`hooks.after_specify` の確認と完了報告の前に業務一覧を作成または更新する。

1. 成果物は `SPEC_FILE` と同じフォルダの `業務一覧.md` とする。初回はプロジェクトルートの `.specify/presets/project-custom/templates/business-list-template.md` を使う。既存の一覧を更新するときは、変更対象の行に差分を反映し、変更履歴と採番済みの `Biz-` 形式の ID を引き継ぐ。旧様式に作成者・作成日が記載されている場合は、その情報をもとに履歴の先頭に「初版作成」を記録する。
2. 冒頭にシステム名を記載し、その下に「更新日」「更新者」「更新概要」の3列で変更履歴を設ける。初回は「初版作成」と記載し、内容を更新した場合は変更点が分かる概要を1行追記する。更新日は `YYYY-MM-DD` で記載する。対象業務はユーザー入力、仕様書、確認済みの内容に基づく。不明な項目は「要確認」とし、確認内容を `spec.md` の要確認事項に記載する。
3. `spec.md` の「業務一覧」節から `[業務一覧](業務一覧.md)` で参照する。既存仕様の更新では、節がなければ追加し、リンクの重複を避ける。
4. 業務一覧の「関連ドキュメント」節に、概要業務フロー図と業務フロー図への相対リンクを置く。既存の一覧で「図面の参照」節がある場合は見出しを変更し、既存のリンクを引き継ぐ。
5. 業務一覧の「要確認事項」節に「業務ID」「要確認事項」の表を置き、確認する内容を1件につき1行で記載する。既存の箇条書きは表に移し、業務にひも付く項目には対象業務の ID を記載する。確認事項がない場合は「該当なし」と記載する。
6. 完了前に、変更履歴とリンク先を確認する。業務一覧で ID が一意であること、要確認事項の ID が一覧にあること、各図に掲載した業務の ID と名称が一覧と一致すること、対応フロー欄が対象の図と対応することを確認する。業務一覧のパスと確認結果を完了報告に含める。

### 業務一覧の記述ルール

- 1行に1業務を記載する。項番は一覧の表示順とする。業務 ID は `Biz-01`、`Biz-02` のように、`Biz-` に `01` からの連番を付ける。1桁の番号には先頭にゼロを付ける。追加は採番済みの最大番号の次から割り当て、並べ替えや名称変更の際も採番済み ID を維持する。
- 旧 `GYOMU-xx`・`GYOUMU-xx` 形式からの変更では、同じ業務の番号部分を引き継ぐ。番号が現在の ID と衝突する場合や他の旧形式から移行する場合は、既存 ID の最大番号の次から割り当てる。図の旧番号は業務名と業務内容で対応を確認し、業務一覧・両方の図・要確認事項に新しい ID を反映する。対応が不明な場合は要確認事項に記載する。
- 業務名は対象と目的が分かる名称を使う。概要は目的と結果が分かるよう1〜2文で記載する。詳細手順と分岐は業務フロー図に記載する。
- アクターは担当の役割・組織・外部システムの名称、データは業務上の情報名を記載する。複数の項目は「、」で区切り、用語は仕様書・図面と揃える。
- 対応フローには、照合した図面の「業務 ID 業務名」を記載する。対応が未確認なら「要確認」とし、対応する図がないことを確認できた場合は「該当なし」と記載する。

## 担当 PJ の成果物 — 機能一覧

先に業務一覧と業務フロー図を作成または更新し、`hooks.after_specify` の確認と完了報告の前に機能一覧を作成または更新する。

1. 成果物は `SPEC_FILE` と同じフォルダの `機能一覧.md` とする。初回はプロジェクトルートの `.specify/presets/project-custom/templates/function-list-template.md` を使う。既存の一覧は変更対象の行に差分を反映し、採番済みの機能 ID と変更履歴を引き継ぐ。
2. 冒頭にシステム名と変更履歴を置く。「更新日」「更新者」「更新概要」の3列を使い、初回は「初版作成」、内容を変更した場合はその変更を1行で記載する。更新日は `YYYY-MM-DD` で記載する。
3. ユーザー入力、仕様書、業務フロー図、確認済みの内容から、対象機能と関連業務を特定する。業務 ID・業務名は業務一覧の値を使用する。関連業務や実行条件が未確定の場合は該当欄に「要確認」と記載し、「要確認事項」の表に機能 ID と確認内容を1件1行で記載する。確認事項がなければ「該当なし」と記載する。
4. `spec.md` の「機能一覧」節から `[機能一覧](機能一覧.md)` で参照する。既存仕様に節がなければ追加し、同じリンクの重複を避ける。機能一覧の「関連ドキュメント」節には業務一覧・業務フロー図への相対リンクを置く。
5. 完了前に、機能 ID の形式と一意性、業務 ID・業務名と業務一覧の一致、要確認事項の機能 ID、相対リンクの有効性を確認する。機能一覧のパスと確認結果を完了報告に含める。

### 機能一覧の記述ルール

- 1行に1機能を記載する。登録・照会・変更など、利用者の目的と結果が異なる操作は別の行にする。項番は表示順とする。
- 機能 ID は `Func-01`、`Func-02` のように、`Func-` に `01` からの連番を付ける。1桁の番号には先頭にゼロを付ける。新規機能には採番済みの最大番号の次を割り当て、並べ替えや関連業務の変更でも既存の機能 ID を維持する。
- 複数の業務で使う共通機能は1行に記載し、該当する業務 ID と業務名をそれぞれの欄に同じ順序で「、」区切りで記載する。
- アクター欄には機能を利用する担当の役割・組織・外部システムを記載する。機能名は対象と操作が分かる名称とし、概要には機能の目的と結果を1〜2文で記載する。用語は仕様書・業務一覧・業務フロー図と揃える。
- 実行区分は「オンライン」「バッチ」「オンライン・バッチ」から、確認済みの区分を記載する。実行可能時間帯は確認済みの業務条件を記載する。複数の実行区分で時間帯が異なる場合は、それぞれの区分と時間帯が対応するように記載する。

## 担当 PJ の成果物 — 画面一覧

業務一覧と機能一覧を作成または更新した後、`hooks.after_specify` の確認と完了報告の前に画面一覧を作成または更新する。

1. 成果物は `SPEC_FILE` と同じフォルダの `画面一覧.md` とする。初回はプロジェクトルートの `.specify/presets/project-custom/templates/screen-list-template.md` を使う。既存一覧は変更対象の行に差分を反映し、採番済みの画面 ID と変更履歴を引き継ぐ。
2. 冒頭にシステム名と「更新日」「更新者」「更新概要」の変更履歴を記載する。更新日は `YYYY-MM-DD` とし、初回は「初版作成」、内容を変更した場合は変更点を1行追記する。
3. ユーザー入力、仕様書、業務一覧、機能一覧、確認済みの内容をもとに、画面と利用者を特定する。業務 ID・業務名は業務一覧、関連機能の ID は機能一覧から記載する。対応が未確定の項目には「要確認」と記載し、「要確認事項」の表に画面 ID と確認内容を1件1行で記載する。確認事項がなければ「該当なし」と記載する。
4. `spec.md` の「画面一覧」節から `[画面一覧](画面一覧.md)` で参照する。既存仕様に節がなければ追加し、リンクの重複を避ける。画面一覧の「関連ドキュメント」節には業務一覧と機能一覧への相対リンクを置き、画面遷移図がある場合はそのリンクも追加する。
5. 完了前に、画面 ID の形式と一意性、業務 ID・業務名と業務一覧の一致、関連機能の ID と機能一覧の一致、要確認事項の画面 ID、相対リンクの有効性を確認する。画面遷移図がある場合は画面 ID と画面名も照合する。画面一覧のパスと確認結果を完了報告に含める。

### 画面一覧の記述ルール

- 1行に1画面を記載し、項番は表示順とする。画面 ID は `Scr-01`、`Scr-02` のように `01` からの連番とする。1桁の番号には先頭にゼロを付ける。新規画面は採番済みの最大番号の次を割り当て、並べ替えや名称変更でも画面 ID を維持する。
- 共通画面は1行にまとめ、業務 ID・業務名はそれぞれの欄に同じ順序で「、」区切りで記載する。関連機能が複数あれば `Func-xx` を「、」で区切る。画面遷移図では同じ `Scr-xx` と画面名を使う。
- アクター欄には画面を利用する役割を列挙する。概要には画面の目的と利用者ができる操作を1〜2文で記載する。遷移の詳細は画面遷移図、レイアウトや入力チェックは Plan の画面設計で扱う。

## 担当 PJ の成果物 — 画面遷移図

画面一覧を作成または更新した後、`hooks.after_specify` の確認と完了報告の前に画面遷移図を作成または更新する。

1. 成果物は `SPEC_FILE` と同じフォルダの `画面遷移図.drawio` とする。初回はプロジェクトルートの `.specify/presets/project-custom/assets/screen-transition.drawio` をコピーする。既存の図面は確認済みの差分を反映し、変更対象外のページ・配置・手修正を引き継ぐ。
2. 各ページにシステム名、対象の操作フロー、凡例を置く。画面の矩形には、1行目に画面一覧と同じ `Scr-xx`、2行目に画面名を記載する。新たな画面が仕様で確定した場合は、画面一覧に ID を割り当ててから図に追加する。
3. 仕様書、ユーザー入力、確認結果に基づき、操作前の画面から遷移先へ矢印を引く。矢印に操作名を記載し、遷移先が条件によって変わる場合は条件を併記する。開始画面、遷移先や条件が未確定の場合は、`spec.md` の要確認事項に記録する。
4. `spec.md` の「画面遷移図」節と `画面一覧.md` の「関連ドキュメント」節に `[画面遷移図](画面遷移図.drawio)` を置く。更新時は既存のリンクを利用し、リンクの重複を避ける。
5. 完了前に、図面 XML の解析、ページ ID とページ内セル ID の一意性、画面一覧との ID・画面名の一致、両端を持つ矢印と遷移ラベル、接続記号の遷移先、相対リンクの有効性を確認する。図面パスと確認結果を完了報告に含める。

### 画面遷移図の記述ルール

- 主経路は左から右に置く。画面が多い場合は操作単位でページを分け、ページ名には操作のまとまりが分かる名称を使う。
- 同じ戻り先に向かう経路は共通の接続記号でまとめられる。別ページに続く場合は、接続記号に接続先のページ名と画面 ID を併記する。
- 確認済みの戻る・中止・エラーの経路も表す。同じ画面に留まるエラーを示す場合は、その画面に戻る自己ループを使う。
- 開始・終了を補う記号には状態を記載し、画面の矩形と見分けられるようにする。図形、矢印、ラベルは draw.io で個別に編集できるセルにする。

## 担当 PJ の成果物 — 外部インターフェース一覧

概要業務フロー図、業務一覧、機能一覧を作成または更新した後、`hooks.after_specify` の確認と完了報告の前に外部インターフェース一覧を作成または更新する。

1. 成果物は `SPEC_FILE` と同じフォルダの `外部インターフェース一覧.md` とする。初回はプロジェクトルートの `.specify/presets/project-custom/templates/external-interface-list-template.md` を使う。既存一覧は差分を反映し、採番済みの I/F ID と変更履歴を引き継ぐ。
2. システム名と変更履歴（更新日・更新者・更新概要）を記載する。更新日は `YYYY-MM-DD` とし、初回は「初版作成」、変更時は今回の変更点を追記する。「対象インターフェース」と「接続・転送要件」は同じ I/F ID で対応させる。
3. 連携先・データの流れを概要業務フロー図と照合し、業務 ID は業務一覧、機能 ID は機能一覧を参照する。未確定の項目は要確認事項の表に I/F ID・項目・確認内容を記載する。送受信区分が未確定の場合は空欄とし、ほかの未確定項目には「要確認」を記載する。適用されないことが確認済みの項目には「該当なし」と記載する。
4. `spec.md` の「外部インターフェース一覧」節から `[外部インターフェース一覧](外部インターフェース一覧.md)` で参照する。外部インターフェース一覧の「関連ドキュメント」に業務一覧・機能一覧・概要業務フロー図への相対リンクを置き、既存のリンクを引き継ぐ。
5. 完了前に、I/F ID の一意性、両表の I/F ID の一致、業務・機能の参照先、概要業務フロー図と送受信区分の一致、相対リンクを確認する。送受信区分の記入済みの値が「送信」「受信」のいずれかであり、空欄には要確認事項があることを確認する。一覧のパスと確認結果を完了報告に含める。

### 外部インターフェース一覧の記述ルール

- I/F ID は `IF-01` から連番で割り当て、1桁には先頭にゼロを付ける。新規連携は既存の最大番号の次から採番し、名称変更や並べ替えでも同じ ID を維持する。
- 送受信区分には、自システムから外部へ送る場合は「送信」、外部から自システムへ届く場合は「受信」と記載する。要求と応答や結果通知は方向ごとに1行ずつ記載し、それぞれに I/F ID を割り当てる。応答・結果通知の概要に対応する要求の I/F ID を記載する。旧様式の「配信」「集信」はそれぞれ「送信」「受信」に変換し、双方向を1行に記載した既存の連携は方向を確認してから2行にする。
- 利用タイミングには連携の契機、利用頻度には周期や回数と単位を記載する。「全件/差分」には、対象範囲を毎回すべて送受信する場合は「全件」、前回からの変更分を送受信する場合は「差分」と記載する。都度の単件など、この区分が適用されないことを確認できた場合は「該当なし」と記載する。
- 「既存/新規/変更」には転送データの扱いを示す「既存」「新規」「変更」のいずれかを記載する。旧様式を更新する場合は「転送データの変更区分」の値を引き継ぐ。送受信する情報の名前は、必要に応じて対象インターフェースの概要に記載する。
- 「プロトコル」には確認済みのプロトコル名（例 `HTTPS`、`SFTP`）を記載する。担当者が手で受け渡す場合は「手動（所定フォルダへファイル配置）」のように、手動であることと作業内容を記載する。プロトコルや作業内容が未確定の場合は「要確認」とし、確認する内容を要確認事項に記録する。旧様式では「接続方式」の確認済みの値をこの欄に引き継ぐ。
- ファイル形式、文字コード、改行コード、デリミタ、最大サイズ・件数、保存期間・場所には、連携先と確認した条件を記載する。文字コード（例 `UTF-8`）、改行コード（例 `CRLF`）、デリミタ（例「カンマ」）はそれぞれの欄に置く。ファイル転送や区切り文字などが適用されないことを確認した欄には「該当なし」と記載する。API の項目定義やファイルレイアウトなどは後続設計に同じ I/F ID を引き継ぐ。

## 担当 PJ の成果物 — API一覧

機能一覧と外部インターフェース一覧を作成または更新した後、`hooks.after_specify` の確認と完了報告の前に API 一覧を作成または更新する。

1. 成果物は `SPEC_FILE` と同じフォルダの `API一覧.md` とする。初回はプロジェクトルートの `.specify/presets/project-custom/templates/api-list-template.md` を使う。既存一覧は変更対象の行に差分を反映し、採番済みの API ID と変更履歴を引き継ぐ。
2. 冒頭にシステム名と変更履歴を記載する。変更履歴は「更新日」「更新者」「更新概要」の表とし、更新日は `YYYY-MM-DD` で記載する。ユーザー入力、仕様書、機能一覧、外部インターフェース一覧、確認済みの内容をもとに対象の呼出操作を特定する。
3. 機能 ID は機能一覧、関連 I/F ID は外部インターフェース一覧を参照する。外部連携のある API は、呼出元・提供元と、関連 I/F の送受信区分の整合を確認する。外部連携を伴わないことが確認されている場合は関連 I/F ID を「該当なし」とする。根拠が不足する項目は「要確認」とし、確認する内容を API ID 付きで要確認事項に記載する。
4. `spec.md` の「API一覧」節から `[API一覧](API一覧.md)` で参照する。API 一覧の「関連ドキュメント」節には機能一覧と外部インターフェース一覧への相対リンクを置き、既存リンクの重複を避ける。
5. 完了前に API ID の一意性、確定済みの提供元・メソッド・パスの組み合わせに重複がないこと、機能 ID と I/F ID の参照先、要確認事項、相対リンクを確認する。成果物のパスと確認結果を完了報告に含める。

### API一覧の記述ルール

- 1行に1つの呼出操作を記載する。項番は表示順とし、API ID は `API-01` からの連番とする。1桁の番号には先頭にゼロを付ける。追加は採番済みの最大番号の次を割り当て、名前や表示順を変更しても既存の ID を引き継ぐ。同じ API を複数の機能が使う場合は1行にまとめ、対応する `Func-xx` を「、」で区切る。
- 呼出元と提供元にはアプリケーションやシステムの名称を記載する。HTTP API のメソッドは `GET`、`POST` などの大文字、パスは `/reservations/{reservationNumber}` のような相対パスで記載する。メソッド・パスが仕様で未確定なら、該当欄を「要確認」とし、仮の値を確定事項として扱わない。
- 入力と結果には業務上の情報名と主な結果を記載する。業務上重要な失敗や利用権限は、確認済みの条件を補記する。Plan の API 仕様書に同じ API ID を引き継ぎ、項目の型・必須条件、HTTP ステータスコード、エラー応答、認証方式などを具体化する。

## 担当 PJ の成果物 — 帳票一覧

業務一覧と機能一覧を作成または更新した後、`hooks.after_specify` の確認と完了報告の前に帳票一覧を作成または更新する。

1. 成果物は `SPEC_FILE` と同じフォルダの `帳票一覧.md` とする。初回はプロジェクトルートの `.specify/presets/project-custom/templates/report-list-template.md` を使う。既存一覧を更新するときは変更対象の行に差分を反映し、採番済みの帳票 ID と変更履歴を引き継ぐ。
2. システム名を記載し、変更履歴に更新日（`YYYY-MM-DD`）、更新者、更新概要を記録する。「対象帳票」と「出力・保存要件」の両方を同じ帳票 ID で記載する。業務 ID・業務名は業務一覧、機能 ID・機能名は機能一覧の値を使う。
3. 出力・保存要件は仕様書、ユーザー入力、確認済みの業務ルールを根拠に記載する。未確定の項目は「要確認」とし、帳票 ID、確認する項目、確認内容を「要確認事項」の表に記載する。帳票に適用されないことが確認済みの項目は「該当なし」と記載する。
4. `spec.md` の「帳票一覧」節から `[帳票一覧](帳票一覧.md)` で参照する。帳票一覧の「関連ドキュメント」節には業務一覧と機能一覧への相対リンクを置き、既存リンクの重複を避ける。
5. 完了前に、帳票 ID の一意性、両表の帳票 ID の一致、業務と機能の参照先、要確認事項、相対リンクを確認する。セキュリティ条件と出力条件が下記のルールに沿っていることを確認し、帳票一覧のパスと確認結果を完了報告に含める。

### 帳票一覧の記述ルール

- 1帳票に1つの ID を割り当てる。帳票 ID は `Rpt-01`、`Rpt-02` のように `01` から採番し、1桁の番号には先頭にゼロを付ける。追加は採番済みの最大番号の次から割り当て、名称や表示順の変更でも ID を維持する。Plan の帳票設計・レイアウトでも同じ ID を使う。
- 出力タイミングには発行契機や周期（例「月次締め後」）、帳票データ作成方法には確認済みの生成方法（例「バッチ出力」）を記載する。保存期間には起算点と期間、再出力には可否と適用条件を記載する。
- **セキュリティ条件**には、どの役割が何をできるか、どの配布先に渡せるか、帳票のどの情報にどの制限が適用されるかを、確認済みの範囲で記載する。記述例は「請求担当者のみ出力可」「社外配布版は口座番号の末尾4桁だけ表示する」。
- **出力条件**には、どの業務状態・対象データ・操作に対して発行するかを記載する。除外条件が確認済みの場合は併記する。記述例は「予約が確定した場合に発行する。取消済みの予約は対象外とする」。
- 記述例は書き方の参考とし、対象帳票に転用する場合は仕様で確認する。両欄とも、資料の値が「あり」「なし」だけで意味や対象が確認できない場合は「要確認」とし、確認したい権限、制限、発行条件などを帳票 ID とともに記録する。

## 担当 PJ の成果物 — ステートチャート図

業務フロー図・業務一覧・機能一覧を作成または更新した後、`hooks.after_specify` の確認と完了報告の前にステートチャート図を作成または更新する。

1. 成果物は `SPEC_FILE` と同じフォルダの `ステートチャート図.md` とする。初回はプロジェクトルートの `.specify/presets/project-custom/templates/statechart-template.md` を使う。既存の文書は対象ステータスごとに差分を反映し、変更対象外の章と変更履歴を引き継ぐ。更新日は `YYYY-MM-DD` で記載する。
2. 冒頭にシステム名・変更履歴・「対象ステータス一覧」を置く。一覧には対象ステータス、管理対象と単位、関連業務 ID、扱う範囲を記載する。対象ごとに「ツアー予約の予約状態」のような章を作り、「対象と範囲」「ステートチャート図」「遷移表」の順に記載する。
3. ユーザー入力、仕様書、業務フロー図、確認済みの内容から、対象ごとの状態と遷移を特定する。図は Mermaid の `stateDiagram-v2` で記述し、遷移表に「遷移元」「契機」「条件」「遷移先」「関連機能」を記載する。関連業務には業務一覧の `Biz-xx`、関連機能には機能一覧の `Func-xx` を使う。未確定の事項は対象ステータスを付けて要確認事項に記録する。
4. `spec.md` の「ステートチャート図」節から `[ステートチャート図](ステートチャート図.md)` で参照する。ステートチャート図の「関連ドキュメント」には業務一覧、業務フロー図、機能一覧への相対リンクを置く。既存のリンクを引き継ぎ、重複を避ける。
5. 完了前に、対象ステータス一覧と各章が対応すること、図と遷移表で遷移元・契機・条件・遷移先が一致すること、業務・機能 ID とリンク先が実在することを確認する。「要確認」の機能には対応する確認事項を記載する。成果物のパスと確認結果を完了報告に含める。

### ステートチャート図の記述ルール

- 1章で1つのステータスを扱い、管理対象と単位を明示する。状態名は「確定済み」「取消済み」のように業務上の状態で記載する。
- 矢印は遷移元から遷移先に引き、ラベルは「契機［条件］」の形にする。条件がなければ契機だけを記載する。同じ契機から分岐するときは、行き先を区別できる業務条件を記載する。開始は対象が業務上記録される契機に使い、以後の遷移がないことを確認できた場合に終了を記載する。
- 失敗後に状態が変わらないときは、状態の確認に必要な場合に自己ループで示す。別のステータスの変化が関わる場合は、当該章への参照を添えて遷移の契機または条件に記載する。

## 担当 PJ の成果物 — 非機能要求グレード表

仕様書と関連する成果物を作成または更新した後、`hooks.after_specify` の確認と完了報告の前に非機能要求グレード表を作成または更新する。

1. 成果物は `SPEC_FILE` と同じフォルダの `非機能要求グレード表.md` とする。プロジェクトルートの `.specify/presets/project-custom/templates/nonfunctional-grade-template.md` をひな型、`.specify/presets/project-custom/assets/nonfunctional-grade-catalog.json` を参照定義として使う。参照定義の `requirement_id` は成果物に表示する要求ID、`id` は参照元の項番を表す。
2. 冒頭にシステム名、変更履歴、評価対象となる新システムの業務範囲・利用条件を記載する。初回はひな型の全行を使用する。既存表の更新時は要求IDで既存の判断を引き継ぎ、未掲載の指標をひな型と参照定義に従って追加する。元の項番や全大文字のプレフィックスを使用している表は参照定義で照合し、行のIDと文書内の参照を同じ指標の要求IDに置き換える。
3. 大項目を「可用性」「性能・拡張性」「運用・保守性」「移行性」「セキュリティ」「システム環境・エコロジー」の6章とし、各指標を参照定義の順序で1行ずつ掲載する。「要求レベル」「要求内容」「確定状態」「判断根拠／要確認事項」を記載する。
4. `spec.md` の「非機能要求グレード表」節から `[非機能要求グレード表](非機能要求グレード表.md)` で参照する。既存仕様に節がなければ追加し、リンクの重複を避ける。
5. 完了前に、表と参照定義の要求IDの集合が一致し、各要求IDが所属する章に一度だけ現れ、記入した要求レベルが該当指標の定義にあることを確認する。章ごとの件数、未確定の指標、相対リンクを確認し、成果物のパスと確認結果を完了報告に含める。

### 非機能要求グレード表の記述ルール

- 要求IDのプレフィックスは先頭だけを大文字とする。章ごとに可用性 `Avail-`、性能・拡張性 `Perf-`、運用・保守性 `Ops-`、移行性 `Mig-`、セキュリティ `Sec-`、システム環境・エコロジー `Env-` を使う。番号と独自項番の末尾は参照元から引き継ぐ。例は `A.1.3.2` に対応する `Avail-1.3.2` と `D.4.1.2-NTTD改` に対応する `Mig-4.1.2-NTTD改`。
- 参照定義の小項目説明、レベル別定義、備考、運用コストへの影響、システムモデル別の選択条件を判断に使う。モデルの選択レベルは参考値として扱い、対象システムの条件と根拠を確認して要求レベルを記載する。レベル0の意味は指標別の定義に従う。
- 確定状態には「確定」「仮定」「要確認」「適用外」を使う。確定済みの要求には合意や根拠、仮定には前提と確認内容を記載する。未確定で要求レベルを決められない場合は要求レベル欄を「—」とし、判断に必要な情報を書く。適用外の指標は行を残して理由を記載する。
- 要求内容に数値目標を書く場合は単位、対象範囲、測定条件を記載する。重複する指標は両方の行を残し、同じ要求を参照する場合は判断根拠欄に参照先の要求IDを記載する。重複指標の要求レベルは各指標の定義に照らして確認する。