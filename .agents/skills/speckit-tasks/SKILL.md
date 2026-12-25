---
name: speckit-tasks
description: Generate an actionable, dependency-ordered tasks.md for the feature based
  on available design artifacts.
compatibility: Requires spec-kit project structure with .specify/ directory
metadata:
  author: github-spec-kit
  source: preset:project-custom
  version: 0.36.1
---

# Speckit Tasks Skill

## User Input

```text
$ARGUMENTS
```

You **MUST** consider the user input before proceeding (if not empty).

## Pre-Execution Checks

**Check for extension hooks (before tasks generation)**:
- Check if `.specify/extensions.yml` exists in the project root.
- If it exists, read it and look for entries under the `hooks.before_tasks` key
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

1. **Setup**: Run `.specify/scripts/powershell/setup-tasks.ps1 -Json` from repo root and parse FEATURE_DIR, TASKS_TEMPLATE_CONTENT, TASKS_TEMPLATE, and AVAILABLE_DOCS list. `FEATURE_DIR` and `TASKS_TEMPLATE` must be absolute paths when provided. `AVAILABLE_DOCS` is a list of document names/relative paths available under `FEATURE_DIR` (for example `research.md` or `contracts/`). For single quotes in args like "I'm Groot", use escape syntax: e.g 'I'\''m Groot' (or double-quote if possible: "I'm Groot").

2. **Load design documents**: Read from FEATURE_DIR:
   - **Required**: plan.md (tech stack, libraries, structure), spec.md (user stories with priorities)
   - **Optional**: data-model.md (entities), contracts/ (interface contracts), research.md (decisions), quickstart.md (test scenarios)
   - **IF EXISTS**: Load `.specify/memory/constitution.md` for project principles and governance constraints
   - Note: Not all projects have all documents. Generate tasks based on what's available.

3. **Execute task generation workflow**:
   - Load plan.md and extract tech stack, libraries, project structure
   - Load spec.md and extract user stories with their priorities (P1, P2, P3, etc.)
   - If data-model.md exists: Extract entities and constrained fields, including constraints encoded in field types, and map to user stories
   - If contracts/ exists: Map interface contracts to user stories
   - If research.md exists: Extract decisions for setup tasks
   - Generate tasks organized by user story (see Task Generation Rules below)
   - Generate dependency graph showing user story completion order
   - Create parallel execution examples per user story
   - Validate task completeness (each user story has all needed tasks, independently testable)
   - If data-model.md has constrained fields: Verify every constrained field has an explicit, resolving citation to `data-model.md` and its `Entity.field` in at least one implementing task; correct missing or unresolved citations before returning tasks.md

4. **Generate tasks.md**: Use TASKS_TEMPLATE_CONTENT (from the JSON output above) as the structure. For compatibility with older setup scripts that omit TASKS_TEMPLATE_CONTENT, read TASKS_TEMPLATE instead. Fill with:
   - Correct feature name from plan.md
   - Phase 1: Setup tasks (project initialization)
   - Phase 2: Foundational tasks (blocking prerequisites for all user stories)
   - Phase 3+: One phase per user story (in priority order from spec.md)
   - Each phase includes: story goal, independent test criteria, tests (if requested), implementation tasks
   - Final Phase: Polish & cross-cutting concerns
   - All tasks must follow the strict checklist format (see Task Generation Rules below)
   - Clear file paths for each task
   - Dependencies section showing story completion order
   - Parallel execution examples per story
   - Implementation strategy section (MVP first, incremental delivery)

## Mandatory Post-Execution Hooks

**You MUST complete this section before reporting completion to the user.**

Check if `.specify/extensions.yml` exists in the project root.
- If it does not exist, or no hooks are registered under `hooks.after_tasks`, skip to the Completion Report.
- If it exists, read it and look for entries under the `hooks.after_tasks` key.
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

Output path to generated tasks.md and summary:
- Total task count
- Task count per user story
- Parallel opportunities identified
- Independent test criteria for each story
- Suggested MVP scope (typically just User Story 1)
- Format validation: Confirm ALL tasks follow the checklist format (checkbox, ID, labels, file paths)

Context for task generation: $ARGUMENTS

The tasks.md should be immediately executable - each task must be specific enough that an LLM can complete it without context beyond the feature's design documents. This does not require copying those documents into task descriptions.

## Task Generation Rules

**CRITICAL**: Tasks MUST be organized by user story to enable independent implementation and testing.

**Tests are OPTIONAL**: Only generate test tasks if explicitly requested in the feature specification or if user requests TDD approach.

### Checklist Format (REQUIRED)

Every task MUST strictly follow this format:

```text
- [ ] [TaskID] [P?] [Story?] Description with file path
```

**Format Components**:

1. **Checkbox**: ALWAYS start with `- [ ]` (markdown checkbox)
2. **Task ID**: Sequential number (T001, T002, T003...) in execution order
3. **[P] marker**: Include ONLY if task is parallelizable (different files, no dependencies on incomplete tasks)
4. **[Story] label**: REQUIRED for user story phase tasks only
   - Format: [US1], [US2], [US3], etc. (maps to user stories from spec.md)
   - Setup phase: NO story label
   - Foundational phase: NO story label
   - User Story phases: MUST have story label
   - Polish phase: NO story label
5. **Description**: Clear action with exact file path

**Examples**:

- ✅ CORRECT: `- [ ] T001 Create project structure per implementation plan`
- ✅ CORRECT: `- [ ] T005 [P] Implement authentication middleware in src/middleware/auth.py`
- ✅ CORRECT: `- [ ] T012 [P] [US1] Create User model in src/models/user.py`
- ✅ CORRECT: `- [ ] T014 [US1] Implement UserService in src/services/user_service.py`
- ❌ WRONG: `- [ ] Create User model` (missing ID and Story label)
- ❌ WRONG: `T001 [US1] Create model` (missing checkbox)
- ❌ WRONG: `- [ ] [US1] Create User model` (missing Task ID)
- ❌ WRONG: `- [ ] T001 [US1] Create model` (missing file path)

### Task Organization

1. **From User Stories (spec.md)** - PRIMARY ORGANIZATION:
   - Each user story (P1, P2, P3...) gets its own phase
   - Map all related components to their story:
     - Models needed for that story
     - Services needed for that story
     - Interfaces/UI needed for that story
     - If tests requested: Tests specific to that story
   - Mark story dependencies (most stories should be independent)

2. **From Contracts**:
   - Map each interface contract → to the user story it serves
   - If tests requested: Each interface contract → contract test task [P] before implementation in that story's phase

3. **From Data Model**:
   - Map each entity to the user story(ies) that need it
   - If entity serves multiple stories: Put in earliest story or Setup phase
   - Relationships → service layer tasks in appropriate story phase
   - data-model.md is the canonical source for field constraints (max/min length, nullable/required, enum values, validation rules), including constraints encoded in field types
   - Cite each constrained field explicitly using `data-model.md` and its exact `Entity.field` in the implementing task description; plain text or links are acceptable when both are unambiguous. A shared implementing task may cite multiple fields
   - Associate each cited field explicitly with its canonical definition. A field mention elsewhere in the task is not a citation merely because other fields in that task cite data-model.md
   - Use citations instead of duplicated constraint prose. Do not require verbatim copies of constraints in tasks.md. Do not restate unchanged constraints; state a constraint only when the task adds to or narrows the canonical rule, and identify that task-specific addition or narrowing. Task-specific constraints MUST NOT contradict the canonical field definition

4. **From Setup/Infrastructure**:
   - Shared infrastructure → Setup phase (Phase 1)
   - Foundational/blocking tasks → Foundational phase (Phase 2)
   - Story-specific setup → within that story's phase

### Phase Structure

- **Phase 1**: Setup (project initialization)
- **Phase 2**: Foundational (blocking prerequisites - MUST complete before user stories)
- **Phase 3+**: User Stories in priority order (P1, P2, P3...)
  - Within each story: Tests (if requested) → Models → Services → Endpoints → Integration
  - Each phase should be a complete, independently testable increment
- **Final Phase**: Polish & Cross-Cutting Concerns

## Done When

- [ ] tasks.md generated with all phases, task IDs, and file paths
- [ ] Extension hooks dispatched or skipped according to the rules in Mandatory Post-Execution Hooks above
- [ ] Completion reported to user with task count, story breakdown, and MVP scope


## 担当 PJ のテスト項目作成タスク

1. 機能フォルダに `品質ゲート・テスト計画.md` がある場合は、設計資料を読み込む段階でその計画と、計画に記載されたプロジェクトルート相対のテスト観点テンプレートを読む。計画がテスト項目の作成を指定する場合は、標準ルールにおける明示的なテスト依頼として扱う。計画もテスト依頼もない場合は標準ルールに従う。
2. 対象の各階層について、Implementが計画・観点テンプレート・テスト項目表テンプレートを読み、計画で指定した実装ファイル・機能・階層単位のファイルを作成または更新するタスクを作る。仕様・設計ID、ゲートID、出力パスをタスクに明記する。各行の「テストID」の直後に「観点ID」を記載し、観点テンプレートから同じIDの大分類、小分類、テスト観点を転記し、対象機能に合わせて確認手順と期待結果を具体化する。観点を追加した場合は出典と理由を示す。タスクは当該階層のテスト実装・実行に先行させる。 同じ項目表やテストコードを更新するタスクには同時に実行する指定を付けず、担当を1タスクに集約するか依存順を明記する。出力先が重複しないタスクを並行実行できる。
3. テストの実行または手動確認の後に、テストIDに対応する実行時のエビデンスを保存し、対象のテスト項目表にテスト結果、実施日、エビデンスリンクを記入するタスクを置く。画面、生成ファイル、DBの確認は、それぞれスクリーンショット、実際の出力ファイル、DB結果の確認用抜粋を使う。結果は実行した項目に限り `OK` または `NG` を記載する。実行できない項目は未実施として扱い、結果や証跡を作成済みにしない。 計画でSpec Kit外に割り当てた範囲を除き、適用する全階層をImplementで実行するタスクを置く。各タスクには実施主体・環境・時点・判定先ゲートを記載する。Spec Kit外の対象には結果の受領・証跡照合を置く。実行不能な範囲は理由を記録し、他の実行可能な範囲を進める。
4. 計画でカバレッジ計測を行うと決まっている場合は、合意済みのツール導入・設定、C0とC1の計測とレポート保存、目標値と実測値の照合を計画の対象ゲートのタスクに含める。未決定のツール、目標値、実行環境や外部接続があれば、確認・準備を依存条件にする。`tasks.md` には標準のチェックボックス、タスクID、必要なストーリーID、出力ファイルパスを使用する。
5. 計画単位に分けた項目表作成後、テストの実装・実行前に、Implementが別のサブエージェントに設計網羅をレビューさせるタスクを置く。サブエージェントには仕様・設計、テスト計画の確認対象一覧、観点テンプレート、項目表を読み取り専用で渡す。確認対象ID・根拠・指摘・追加テストの要否・必要に応じたテスト案を返させ、Implementのメインエージェントが `設計網羅レビュー.md` に保存する。指摘の採否と理由を残し、必要な修正と再照合を後続のテスト実装・実行の依存条件にする。独立レビューが実施できない場合はレビュー保留を記録する。
6. 項目表へのテスト結果・証跡の記入、カバレッジ計測（対象の場合）、レビュー対応の後に、Implementが `.specify/presets/project-custom/templates/test-coverage-report-template.md` を使用して `テスト網羅レポート.md` を作成・更新するタスクを置く。計画の分母、確認対象IDとテストIDの対応からゲート・階層別の設計網羅率、実施網羅率、合格率を分子・分母付きで集計し、C0・C1、残件、証跡、レビュー結果を関連付ける。必須の未実施・不合格・レビュー保留を判定者に示す。 この段階ではテスト密度を「算出待ち」とし、ソースコード一覧の生成後に更新する。

## 担当 PJ のソースコード一覧

1. `tasks.md` の仕上げに、Implementでソースコード一覧を生成するタスクを置く。テストの実施、結果・証跡の記録、テスト網羅レポートの作成がタスク化されている場合は、それらに依存させる。新規構築は対象ソースの総規模、改修は総規模と修正規模を集計する。改修前の基準コミットは計画または利用者の確認に基づいて指定する。
2. Implementで、実装タスクの対象パス、計画で扱った機能、対象範囲で現在存在するソースと、改修で削除したソースを照合し、機能フォルダに `ソースコード対応.csv` を作る。列は `business_id,feature_id,path` とし、リポジトリルート相対の対象パスごとに1行を記載する。業務ID・機能IDは業務一覧・機能一覧の既存IDを使用する。共通コードなどに複数の関連先がある場合は主担当の1組を記載し、未確定の欄は空欄とする。変更対象外の第三者コード、依存関係、生成済み成果物などは集計範囲から除外する。テストコードや設定を含める場合は集計範囲に明記する。 改修では総規模の範囲に含まれる未変更ファイルもCSVに含める。改名・移動したファイルの行には任意の第4列 `baseline_path` に旧パスを指定し、削除したファイルは `path` に旧パスを入れる。同じファイルを新旧2行で計上しない。 UTF-8以外のソースがある場合は第5列 `encoding` に現行の文字コードを記載し、基準と異なる場合は第6列 `baseline_encoding` も指定する。これらの列を使う際は、第4列 `baseline_path` を省略せず、該当値がなければ空欄とする。
3. コードのStep数は `.specify/presets/project-custom/tools/source-code-counter/` の集計ツールで求める。READMEに従い、実行環境に合わせてPython版 `count_steps.py`、WindowsのPowerShell版 `count_steps.ps1`、LinuxのBash版 `count_steps.sh` から選ぶ。PowerShell版とBash版はclocを使用する。機能フォルダに `ソースコード一覧.md` を生成し、集計に使った版・ツールのバージョンを集計範囲に記録する。前回値と比較する場合は同じ版・バージョンを使う。Step数はコードを含む物理行数とし、空行とコメントのみの行は除く。エージェントによる手計算・推定で補わない。
4. ソースコード一覧のひな型は `.specify/presets/project-custom/templates/source-code-list-template.md`。サマリは業務ID・言語別、機能ID・言語別、言語別の順で記載し、明細は関連業務ID、関連機能ID、コードパス、言語、総Step数、追加Step数、削除Step数、修正Step数を記載する。ツールが未対応の言語、読み取り失敗、重複パスを報告した場合は範囲や入力を確認し、未解決事項は集計結果とともに利用者へ報告する。集計したファイル数とStep数が明細とサマリで一致することを確認する。 基準コミットとの比較には `--baseline`（Python・Bash）または `-Baseline`（PowerShell）を指定する。修正Step数は追加と削除の合計とし、コードを伴わない行は計上しない。パスのみの変更は、旧パスを指定してソース内容に差がなければ0とする。
5. ソースコード一覧の生成・Step数の照合に続けて、Implementが既存の `テスト網羅レポート.md` の「テスト密度」章を追記または置き換えるタスクを置く。ソースコード一覧の生成とテスト項目表の確定に依存させる。初回のテスト網羅レポート生成とこの更新を並行させず、再集計時は既存の密度章を置き換えて重複を防ぐ。ソースコード一覧が生成できなかった場合は算出保留と理由を報告し、以前の値を今回の結果として使わない。
6. 分子は同じ対象版・範囲のテスト項目表で確定した一意のテストIDの件数とし、未実施も含め、再実行・同一ID・複数の観点やゲート参照で増やさない。分母は `ソースコード一覧.md` の同範囲の製品コードの総Step数とする。テストコードや計測対象外の設定を一覧に含む場合は、明細から該当する製品コード分を抽出する。密度は `テスト項目数 ÷ (Step数 ÷ 1,000)` で、項目/kstepとして表示し、件数とStep数も記載する。Step数が0または未確定の場合は「算出不可」と理由を示す。
7. 単体は総合・業務別・業務と言語別・機能別・機能と言語別、結合は総合・業務別・機能別、E2Eは総合・業務別を記載する。結合は内部・外部結合を合わせる。非機能テストは、API・DB・サービス間連携などの確認を結合、利用者の操作や業務フローの開始から結果までの確認をE2Eに分類し、各テストIDをいずれか一方に数える。分類未確定は理由と件数を別記する。型検査、Lint／Format Check、ビルド、画面コンポーネントはこの3密度の集計対象外とする。
8. 業務・機能はテストの主対象をツールの対応CSVとソースコード一覧のIDに対応付け、単体の言語はテスト対象の実装ファイルの言語を用いる。複数対象がある場合も、各集計軸では主対象に1件として記録する。対応が確定しないテストは「未割当」と件数を明記し、特定の区分へ推定で割り当てない。レポートに集計日・対象版・範囲、ソースコード一覧と項目表への参照、分類・除外・未割当の根拠を残す。
