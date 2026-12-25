# Spec Kit Codex 用 Preset カスタマイズ

担当 PJ の文書テンプレートで、Spec Kit の Specify が仕様書、Plan が実装計画を作成できるようにするための Preset 開発リポジトリです。Codex 連携でテンプレートの適用と出力を検証します。Constitution では成果物を日本語で作成する原則を定めています。

## 編集箇所

| 場所 | 内容 |
| --- | --- |
| [presets/project-custom/preset.yml](presets/project-custom/preset.yml) | Preset の定義。適用先のテンプレート名と適用方法を指定 |
| [presets/project-custom/templates/](presets/project-custom/templates/) | Constitution のひな形と、仕様書テンプレートへの追記 |
| [presets/project-custom/assets/](presets/project-custom/assets/) | Preset に同梱する図面ひな型 |
| [.specify/memory/constitution.md](.specify/memory/constitution.md) | このワークスペースに適用した Constitution |
| [作業メモ](docs/speckitカスタム対応内容メモ.md) | 課題、検討結果、日付順の作業記録 |

## セットアップ

Windows の PowerShell 7 で、Git、Python 3.11 以降、Codex CLI を使用します。Spec Kit の検証環境は `1.5.1` を使用します。

`.tools/spec-kit/` がない場合は、リポジトリ直下で仮想環境を作成します。

```powershell
python -m venv .tools/spec-kit
& ./.tools/spec-kit/Scripts/python.exe -m pip install 'specify-cli==1.5.1'
```

作業を始めるときは、リポジトリ直下で次を実行します。設定は現在の PowerShell セッションに適用されます。このワークスペースに導入済みの MinGit がある場合は、同時に PATH に追加します。

```powershell
$specKitScripts = (Resolve-Path '.tools/spec-kit/Scripts').Path
$env:Path = "$specKitScripts;$env:Path"
$env:SPECKIT_PYTHON_EXECUTABLE = Join-Path $specKitScripts 'python.exe'

if (Test-Path -LiteralPath '.tools/git/cmd/git.exe') {
    $minGitPath = (Resolve-Path '.tools/git/cmd').Path
    $env:Path = "$minGitPath;$env:Path"
}

specify version
specify preset list
```

## Preset の反映と確認

`presets/project-custom/` を初めて適用するときは、ローカルに登録します。

```powershell
specify preset add --dev ./presets/project-custom
```

登録済みの Preset を編集したときは、更新します。

```powershell
specify preset update project-custom --dev ./presets/project-custom --priority 10
```

登録または更新後に、適用されたテンプレートを確認します。

```powershell
specify preset resolve constitution-template
specify preset resolve spec-template
```

## 記録の付け方

Preset の変更や検証を行ったら、同じ作業の中で[作業メモ](docs/speckitカスタム対応内容メモ.md)を更新します。

- **課題**には未対応事項、状態、完了と判断できる条件を記載します。
- **検討結果**には決めた内容と理由を記載します。判断を見直した場合は、その経緯が分かるよう日付を添えます。
- **作業記録**には日付、実施内容、確認結果を追記します。
