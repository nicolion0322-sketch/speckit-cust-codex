# ソースコード集計ツール

指定したソースファイルのStep数を数え、Presetのひな型から `ソースコード一覧.md` を生成します。明細を基に、業務ID・言語別、機能ID・言語別、言語別の合計を出力します。ツールはソースファイルをテキストとして読み取ります。

## 実行環境と選び方

| 版 | ファイル | 必要なツール |
| --- | --- | --- |
| Python | `count_steps.py` | Python 3.11以上、同梱の `requirements.txt` |
| Windows | `count_steps.ps1` | Windows PowerShell 5.1またはPowerShell 7、cloc 2.02以上 |
| Linux | `count_steps.sh` | Bash 4以上、awk、GNU coreutils、iconv、cloc 2.02以上 |

3版とも同じ対応CSVとMarkdownひな型を使います。PowerShell版・Bash版はclocの `code` 列を使用します。使用する計測エンジンによってコメント判定や言語名が異なる場合があるため、過去の値と比較するときは同じ版とバージョンで集計します。 [clocのドキュメント](https://github.com/AlDanial/cloc)

## 使用方法

Python 3.11以上と、`requirements.txt` のPygmentsを使用します。ソースを実行せず、Pygmentsでコメントとコードを識別します。[Pygments API](https://pygments.org/docs/api/)

Presetを適用したプロジェクトのルートで実行します。Pythonの仮想環境を使う場合は、同じ環境のPythonで依存関係を導入して集計します。

```powershell
python -m pip install -r .specify/presets/project-custom/tools/source-code-counter/requirements.txt
```

機能フォルダにUTF-8の `ソースコード対応.csv` を作ります。CSVはBOMあり・なし、CRLF・LFに対応します。パスはリポジトリルートからの相対パスです。区切り文字を含む値はCSVの規則に従って引用符で囲みます。

```csv
business_id,feature_id,path
Biz-01,Func-03,src/reservations/ReservationService.java
Biz-01,Func-03,frontend/src/ReservationChange.vue
```

以下は機能フォルダを `specs/003-reservation-change` とした実行例です。

```powershell
python .specify/presets/project-custom/tools/source-code-counter/count_steps.py --root . --mapping specs/003-reservation-change/ソースコード対応.csv --output specs/003-reservation-change/ソースコード一覧.md --scope "Func-03で追加・変更した製品コード"
```

WindowsでPythonを使わない場合は、公式リリースのcloc実行ファイルを用意し、`cloc` としてパスを通すか `-Cloc` に実行ファイルのパスを指定します。 [clocの公式リリース](https://github.com/AlDanial/cloc/releases)

```powershell
& ./.specify/presets/project-custom/tools/source-code-counter/count_steps.ps1 -Root . -Mapping 'specs/003-reservation-change/ソースコード対応.csv' -Output 'specs/003-reservation-change/ソースコード一覧.md' -Scope 'Func-03の製品コード（PowerShell版、cloc 2.02）'
```

Linuxではclocをインストールしてから、Bashで実行します。既定と異なるclocを使う場合は `--cloc` で指定します。

```bash
bash .specify/presets/project-custom/tools/source-code-counter/count_steps.sh --root . --mapping 'specs/003-reservation-change/ソースコード対応.csv' --output 'specs/003-reservation-change/ソースコード一覧.md' --scope 'Func-03の製品コード（Bash版、cloc 2.02）'
```

カウント対象はCSVに記載したファイルです。共通コードは主担当の業務・機能IDを1組指定します。空欄のIDは「未割当」として集計します。重複パス、未対応の拡張子、読めないファイルがある場合はエラーで終了します。全件の集計が成功した時点でレポートを更新します。

## Step数の数え方

- **総規模**は集計範囲の現行ファイルを数えます。**修正規模**は基準コミットとの追加Step数と削除Step数の合計です。コード1行の書き換えは追加1、削除1になります。

- コードを含む物理行を1 Stepとします。空行とコメントだけの行を除きます。複数の文が同じ行にあっても1 Stepです。
- コードとコメントが同じ行にある場合、その行を数えます。文字列リテラル、文書文字列、コードとしての前処理指令を含む行も対象です。シェル等の先頭shebangは除きます。
- 総規模はCSVに指定した各ファイルの全行を集計します。差分を出す場合も、現行・基準を同じ正規化ルールで読み取ります。
- カウントは字句解析に基づきます。方言やテンプレート構文は対応する字句解析器の解釈に従います。Vue・HTMLなどの埋め込みコードはファイルの言語にまとめて集計します。

## 改修前後の比較

改修前のGitコミットまたはリリースタグを、Python版・Bash版は `--baseline <コミットまたはタグ>`、PowerShell版は `-Baseline '<コミットまたはタグ>'` で指定します。比較先は現在の作業ツリーです。レポートには解決された基準コミットを記録します。指定しない場合は総規模を集計し、変更Stepは「—」になります。

改名・移動したファイルを含む場合は、対応CSVに第4列 `baseline_path` を追加します。内容が同じファイルを移動した場合、修正Step数は0です。削除したファイルは `path` に旧パスを記載し、追加したファイルは現行パスのみ記載します。総規模に含める未変更ファイルもCSVに記載します。

```csv
business_id,feature_id,path,baseline_path
Biz-01,Func-03,src/reservations/ReservationService.java,src/legacy/ReservationService.java
Biz-01,Func-03,src/reservations/ObsoleteValidator.java,
Biz-01,Func-03,src/reservations/NewValidator.java,
```

同じレポート内で基準と現行を同じ集計エンジンで比較します。Python版はコードを含む行を抽出し、PowerShell版・Bash版はclocが空行とコメント行を除いて生成した内容の差分をGitで比較します。コードとコメントが混在する行を編集した場合は変更Stepに含まれることがあります。測定結果を比較するときは同じツールとバージョンを使用します。

## ソースの文字コード・改行

| 指定値の例 | ソースの文字コード |
| --- | --- |
| 空欄、`UTF-8` | UTF-8。BOMあり・なしに対応 |
| `CP932`、`SJIS`、`Shift_JIS` | CP932として読み取る。Shift_JISの共通文字も対象 |
| `EUC-JP`、`EUC` | EUC-JP |

CSVの5列目 `encoding` は現行ソース、6列目 `baseline_encoding` は基準コミット側の文字コードです。基準側を空欄にした場合は現行側と同じ文字コードを使います。任意列は後ろから省略できます。従来の3列・4列のCSVも使えます。改名がなく文字コードだけを指定する場合は、4列目の `baseline_path` を空欄にします。

```csv
business_id,feature_id,path,baseline_path,encoding,baseline_encoding
Biz-01,Func-03,src/Reservation.java,,UTF-8,CP932
Biz-01,Func-03,src/reservations.sql,,EUC-JP,EUC-JP
```

現行・基準のソースを、指定した文字コードで読み取った後、集計用にUTF-8・BOMなし・LFに揃えます。元のソースファイルは変更しません。同じ内容でBOM、文字コード、CRLF／LFだけが異なる場合の修正Step数は0です。読み取りに失敗した場合は対象ファイルを表示して終了します。

## 対応言語・形式

次表はPython版の対応一覧です。PowerShell版とBash版では、インストールしたclocが認識するJava、C#、C/C++、Python、JavaScript、TypeScript、CSS、SQL、Shell、PowerShellなどを集計できます。使用する版の全言語は `cloc --show-lang`、拡張子は `cloc --show-ext` で確認できます。 [cloc対応言語の確認方法](https://github.com/AlDanial/cloc#options)

拡張子と既定ファイル名で判定します。たとえば `.h` はC、`.hpp` はC++として集計します。

| 言語・形式 | 拡張子・ファイル名 |
| --- | --- |
| Python | `.py`、`.pyw`、`.pyi` |
| Java | `.java` |
| Kotlin | `.kt`、`.kts` |
| Scala | `.scala`、`.sc` |
| JavaScript | `.js`、`.mjs`、`.cjs` |
| TypeScript | `.ts`、`.mts`、`.cts` |
| JSX | `.jsx` |
| TSX | `.tsx` |
| Vue | `.vue` |
| HTML | `.html`、`.htm`、`.xhtml` |
| CSS | `.css` |
| SCSS | `.scss` |
| XML | `.xml`、`.xsd`、`.xsl`、`.xslt`、`.svg` |
| JSON | `.json` |
| YAML | `.yaml`、`.yml` |
| TOML | `.toml` |
| SQL | `.sql` |
| Shell | `.sh`、`.bash`、`.zsh` |
| PowerShell | `.ps1`、`.psm1`、`.psd1` |
| Batch | `.bat`、`.cmd` |
| C | `.c`、`.h` |
| C++ | `.cc`、`.cpp`、`.cxx`、`.hh`、`.hpp`、`.hxx` |
| C# | `.cs` |
| Go | `.go` |
| Rust | `.rs` |
| Swift | `.swift` |
| Ruby | `.rb`、`.rake`、`Gemfile`、`Rakefile` |
| PHP | `.php` |
| Lua | `.lua` |
| Perl | `.pl`、`.pm` |
| R | `.r` |
| Dart | `.dart` |
| Dockerfile | `Dockerfile`、`Containerfile`、`.dockerfile` |
| Makefile | `Makefile`、`GNUmakefile`、`.mk` |
| Terraform | `.tf` |
