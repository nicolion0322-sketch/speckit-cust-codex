# システム構成図

**システム名**　[システム名]

## 変更履歴

| 更新日 | 更新者 | 更新概要 |
| --- | --- | --- |
| [YYYY-MM-DD] | [更新者] | 初版作成 |

## 対象範囲と前提

<!-- 対象環境、対象の業務・機能、主な既存基盤の制約や設計上の前提を記載する。 -->

## システム構成

<!-- 図の要素、枠、矢印を対象システムの設計に置き換える。必要に応じて補足図を追加する。 -->

```mermaid
flowchart LR
    user(["利用者"])
    subgraph system["対象システム"]
        entry["利用者の入口"]
        app["アプリケーション"]
        data[("データストア")]
    end
    user -->|操作| entry
    entry -->|処理要求| app
    app -->|読み書き| data
```

**凡例**

<!-- 図形、枠、線とその説明を1組ずつ並べる。補足図にも、その図で使う記号の見本を置く。 -->

```mermaid
%%{init: {"flowchart": {"nodeSpacing": 10, "rankSpacing": 14, "padding": 5}}}%%
flowchart TB
    subgraph symbols[" "]
        direction LR
        actor(["　"])
        actorLabel["利用者"]:::caption
        actor ~~~ actorLabel
        component["　"]
        componentLabel["入口・処理"]:::caption
        actorLabel ~~~ component
        component ~~~ componentLabel
        storage[("　")]
        storageLabel["データ保管先"]:::caption
        componentLabel ~~~ storage
        storage ~~~ storageLabel
        subgraph boundary[" "]
            framePadding["　"]:::hidden
        end
        boundaryLabel["対象システムの境界"]:::caption
        storageLabel ~~~ boundary
        boundary ~~~ boundaryLabel
    end
    subgraph lines[" "]
        direction LR
        normalStart["　"]:::hidden --> normalEnd["　"]:::hidden
        normalLabel["操作・処理要求・読み書きの向き"]:::caption
        normalEnd ~~~ normalLabel
    end
    symbols ~~~ lines
    classDef caption fill:transparent,stroke:transparent;
    classDef hidden fill:transparent,stroke:transparent,color:transparent;
    style symbols fill:transparent,stroke:transparent
    style lines fill:transparent,stroke:transparent
```

## 構成要素

| 構成要素 | 役割 | 製品・技術 | 配置・台数 | 保持するデータ・補足 |
| --- | --- | --- | --- | --- |
| [図上の名称] | [役割] | [製品・技術] | [環境・配置・台数] | [対象データや補足] |

## 可用性・復旧

| 対象・要求 | 採用方式 | 障害時の挙動 | 確認方法・残課題 |
| --- | --- | --- | --- |
| [対象・要求IDまたは出典] | [冗長化・バックアップなど] | [切替・復旧と対象範囲] | [試験観点または要確認事項] |

## 主な設計判断

| 判断 | 採用理由・前提 |
| --- | --- |
| [製品・方式などの判断] | [要件や制約との関係] |

## 関連ドキュメント

- [実装計画](./plan.md)
- [仕様書](./spec.md)
<!-- 外部インターフェース一覧、非機能要求グレード表など、実在する関連文書を追加する。 -->

## 要確認事項

| 対象 | 確認内容 | 設計への影響 |
| --- | --- | --- |
| [対象または関連ID] | [確認する内容。ない場合は該当なし] | [判断に与える影響] |
