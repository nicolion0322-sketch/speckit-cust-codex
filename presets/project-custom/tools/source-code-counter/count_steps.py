"""Count source lines from a file-to-feature mapping and render a Markdown report."""

import argparse
import csv
import difflib
import html
import re
import subprocess
import sys
import tempfile
from collections import defaultdict
from dataclasses import dataclass
from pathlib import Path, PureWindowsPath

try:
    from pygments.lexers import get_lexer_by_name
    from pygments.token import Comment
except ModuleNotFoundError:
    sys.exit("Pygments が必要です。同梱の requirements.txt を使用してインストールしてください。")


LANGUAGES = (
    ("Python", "python", (".py", ".pyw", ".pyi")),
    ("Java", "java", (".java",)),
    ("Kotlin", "kotlin", (".kt", ".kts")),
    ("Scala", "scala", (".scala", ".sc")),
    ("JavaScript", "javascript", (".js", ".mjs", ".cjs")),
    ("TypeScript", "typescript", (".ts", ".mts", ".cts")),
    ("JSX", "jsx", (".jsx",)),
    ("TSX", "tsx", (".tsx",)),
    ("Vue", "vue", (".vue",)),
    ("HTML", "html", (".html", ".htm", ".xhtml")),
    ("CSS", "css", (".css",)),
    ("SCSS", "scss", (".scss",)),
    ("XML", "xml", (".xml", ".xsd", ".xsl", ".xslt", ".svg")),
    ("JSON", "json", (".json",)),
    ("YAML", "yaml", (".yaml", ".yml")),
    ("TOML", "toml", (".toml",)),
    ("SQL", "sql", (".sql",)),
    ("Shell", "bash", (".sh", ".bash", ".zsh")),
    ("PowerShell", "powershell", (".ps1", ".psm1", ".psd1")),
    ("Batch", "bat", (".bat", ".cmd")),
    ("C", "c", (".c", ".h")),
    ("C++", "cpp", (".cc", ".cpp", ".cxx", ".hh", ".hpp", ".hxx")),
    ("C#", "csharp", (".cs",)),
    ("Go", "go", (".go",)),
    ("Rust", "rust", (".rs",)),
    ("Swift", "swift", (".swift",)),
    ("Ruby", "ruby", (".rb", ".rake")),
    ("PHP", "php", (".php",)),
    ("Lua", "lua", (".lua",)),
    ("Perl", "perl", (".pl", ".pm")),
    ("R", "r", (".r",)),
    ("Dart", "dart", (".dart",)),
    ("Dockerfile", "docker", (".dockerfile",)),
    ("Makefile", "make", (".mk",)),
    ("Terraform", "terraform", (".tf",)),
)
BY_EXTENSION = {
    extension: (language, lexer)
    for language, lexer, extensions in LANGUAGES
    for extension in extensions
}
BY_FILENAME = {
    "dockerfile": ("Dockerfile", "docker"),
    "containerfile": ("Dockerfile", "docker"),
    "makefile": ("Makefile", "make"),
    "gnumakefile": ("Makefile", "make"),
    "gemfile": ("Ruby", "ruby"),
    "rakefile": ("Ruby", "ruby"),
}
TEMPLATE = Path(__file__).resolve().parents[2] / "templates/source-code-list-template.md"
CSV_COLUMNS = ("business_id", "feature_id", "path")
OPTIONAL_CSV_COLUMNS = ("baseline_path", "encoding", "baseline_encoding")


@dataclass(frozen=True)
class SourceFile:
    business_id: str
    feature_id: str
    path: Path
    language: str
    steps: int
    added: int
    deleted: int


def language_for(path):
    filename = path.name.lower()
    language = BY_FILENAME.get(filename) or BY_EXTENSION.get(path.suffix.lower())
    if language is None:
        raise ValueError(f"未対応の言語です: {path}")
    return language


def code_lines(source, alias):
    lexer = get_lexer_by_name(alias, stripnl=False, ensurenl=False)
    lines_with_code = {}
    line_number = 1
    for token, value in lexer.get_tokens(source):
        is_comment = token in Comment and token not in Comment.Preproc and token not in Comment.PreprocFile
        for index, part in enumerate(value.split("\n")):
            if part.strip() and not is_comment:
                lines_with_code[line_number + index] = True
        line_number += value.count("\n")
    # Some script lexers classify the interpreter directive as a preprocessor token.
    if re.match(r"#![ \t]*(?:/|[A-Za-z])", source):
        lines_with_code.pop(1, None)
    return [line for i, line in enumerate(source.split("\n"), start=1) if i in lines_with_code]


def baseline_file(root, commit, relative, required):
    if not commit:
        return None
    revision = f"{commit}:{relative}"
    result = subprocess.run(["git", "cat-file", "-t", revision], cwd=root, capture_output=True)
    if result.returncode != 0:
        if required:
            raise ValueError(f"基準コミットにファイルがありません: {relative}")
        return None
    if result.stdout.strip() != b"blob":
        raise ValueError(f"基準コミットのパスはソースファイルではありません: {relative}")
    return subprocess.check_output(["git", "cat-file", "blob", revision], cwd=root)


def source_encoding(value):
    name = value.lower().replace("_", "-")
    if name in ("", "utf-8", "utf8"):
        return "utf-8-sig"
    if name in ("sjis", "shift-jis", "cp932", "windows-31j"):
        return "cp932"
    if name in ("euc-jp", "eucjp", "euc"):
        return "euc_jp"
    raise ValueError(f"未対応のソース文字コードです: {value}")


def decode_source(data, encoding, label):
    try:
        return data.decode(encoding).replace("\r\n", "\n").replace("\r", "\n")
    except UnicodeError as error:
        raise ValueError(f"指定された文字コード {encoding} で読み取れません: {label}") from error


def relative_path(value):
    windows_path = PureWindowsPath(value)
    requested = Path(value.replace("\\", "/"))
    if not value or requested == Path(".") or requested.is_absolute() or windows_path.drive or windows_path.root or ".." in requested.parts:
        raise ValueError(f"リポジトリルート相対のソースパスを指定してください: {value!r}")
    return requested


def read_mapping(root, mapping, protected_paths, baseline):
    sources = []
    visited = set()
    visited_baseline = set()
    with mapping.open(encoding="utf-8-sig", newline="") as stream:
        reader = csv.reader(stream, strict=True)
        columns = tuple(next(reader, ()))
        options = (*CSV_COLUMNS, *OPTIONAL_CSV_COLUMNS)
        if len(columns) < len(CSV_COLUMNS) or columns != options[:len(columns)]:
            raise ValueError("対応CSVの見出しは business_id,feature_id,path[,baseline_path[,encoding[,baseline_encoding]]] の順にしてください。")
        for row in reader:
            if not row:
                continue
            if len(row) != len(columns) or any(any(ord(char) < 32 for char in cell) for cell in row):
                raise ValueError(f"対応CSVの{reader.line_num}行目の列数または値が不正です。")
            business_id, feature_id, relative, *fields = (value.strip() for value in row)
            previous, encoding, previous_encoding = (fields + [""] * 3)[:3]
            current_encoding = source_encoding(encoding)
            old_encoding = source_encoding(previous_encoding or encoding)
            if (previous or previous_encoding) and not baseline:
                raise ValueError("baseline_path や baseline_encoding を使う場合は --baseline を指定してください。")
            requested = relative_path(relative)
            path = (root / requested).resolve()
            if not path.is_relative_to(root) or (path.exists() and not path.is_file()):
                raise ValueError(f"ソースファイルのパスが不正です: {relative}")
            if path in visited or path in protected_paths:
                raise ValueError(f"重複または入出力との衝突があるソースパスです: {relative}")
            visited.add(path)
            display_path = requested
            language, lexer = language_for(display_path)
            old_path = relative_path(previous or relative).as_posix()
            before = baseline_file(root, baseline, old_path, required=bool(previous))
            if before is not None:
                if old_path in visited_baseline:
                    raise ValueError(f"基準コミットのソースパスが重複しています: {old_path}")
                visited_baseline.add(old_path)
            if not path.exists() and before is None:
                raise ValueError(f"現在・基準のどちらにもファイルが見つかりません: {relative}")
            after = code_lines(decode_source(path.read_bytes(), current_encoding, display_path), lexer) if path.exists() else []
            old_lines = []
            if before is not None:
                old_alias = language_for(Path(old_path))[1]
                old_lines = code_lines(decode_source(before, old_encoding, old_path), old_alias)
            added = deleted = 0
            if baseline:
                for operation, old_start, old_end, new_start, new_end in difflib.SequenceMatcher(
                    a=old_lines, b=after, autojunk=False
                ).get_opcodes():
                    if operation != "equal":
                        added += new_end - new_start
                        deleted += old_end - old_start
            sources.append(SourceFile(business_id or "未割当", feature_id or "未割当",
                                      display_path, language, len(after), added, deleted))
    return sorted(sources, key=lambda source: source.path.as_posix())


def markdown_row(values):
    return "| " + " | ".join(
        str(value) if isinstance(value, int)
        else f"<code>{html.escape(value).replace('|', '&#124;')}</code>"
        for value in values
    ) + " |"


def render_report(template, sources, scope, baseline):
    by_business = defaultdict(lambda: [0, 0, 0])
    by_feature = defaultdict(lambda: [0, 0, 0])
    by_language = defaultdict(lambda: [0, 0, 0])
    details = []

    def columns(steps, added, deleted):
        return (steps, added, deleted, added + deleted) if baseline else (steps, "—", "—", "—")

    for source in sources:
        for totals in (by_business[source.business_id, source.language],
                       by_feature[source.feature_id, source.language], by_language[source.language]):
            totals[0] += source.steps
            totals[1] += source.added
            totals[2] += source.deleted
        details.append(markdown_row((source.business_id, source.feature_id, source.path.as_posix(),
                                     source.language, *columns(source.steps, source.added, source.deleted))))
    added = sum(source.added for source in sources)
    deleted = sum(source.deleted for source in sources)
    empty = columns(0, 0, 0)
    values = {
        "SCOPE": html.escape(scope),
        "FILE_COUNT": str(len(sources)),
        "TOTAL_STEPS": str(sum(source.steps for source in sources)),
        "BASELINE": baseline or "指定なし",
        "CHANGE_STEPS": f"追加 {added} / 削除 {deleted} / 修正 {added + deleted}" if baseline else "—",
        "BUSINESS_ROWS": "\n".join(markdown_row((*key, *columns(*total))) for key, total in sorted(by_business.items()))
        or markdown_row(("—", "—", *empty)),
        "FEATURE_ROWS": "\n".join(markdown_row((*key, *columns(*total))) for key, total in sorted(by_feature.items()))
        or markdown_row(("—", "—", *empty)),
        "LANGUAGE_ROWS": "\n".join(markdown_row((key, *columns(*total))) for key, total in sorted(by_language.items()))
        or markdown_row(("—", *empty)),
        "DETAIL_ROWS": "\n".join(details) or markdown_row(("—", "—", "—", "—", *empty)),
    }
    for key in values:
        if template.count("{{" + key + "}}") != 1:
            raise ValueError(f"テンプレートの項目を確認してください: {key}")
    return re.sub(r"\{\{([A-Z_]+)\}\}", lambda match: values[match[1]], template)


def write_report(output, report):
    output.parent.mkdir(parents=True, exist_ok=True)
    temporary = None
    try:
        with tempfile.NamedTemporaryFile(
            mode="w", encoding="utf-8", newline="\n", dir=output.parent, delete=False
        ) as stream:
            temporary = Path(stream.name)
            stream.write(report)
        temporary.replace(output)
    finally:
        if temporary is not None:
            temporary.unlink(missing_ok=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path.cwd(), help="リポジトリルート")
    parser.add_argument("--mapping", type=Path, required=True, help="ソースコード対応CSV")
    parser.add_argument("--output", type=Path, required=True, help="Markdownの出力先")
    parser.add_argument("--scope", required=True, help="集計範囲の説明")
    parser.add_argument("--baseline", help="改修前のGitコミットまたはタグ")
    args = parser.parse_args()
    try:
        root = args.root.resolve(strict=True)
        mapping = (root / args.mapping).resolve()
        output = (root / args.output).resolve()
        if not root.is_dir() or not mapping.is_relative_to(root) or not output.is_relative_to(root):
            raise ValueError("対応CSVとレポートの出力先はリポジトリ内を指定してください。")
        if output.suffix.lower() != ".md" or output in (mapping, TEMPLATE):
            raise ValueError("対応CSVやひな型と異なるMarkdownの出力先を指定してください。")
        if not args.scope.strip() or any(character in args.scope for character in "\r\n"):
            raise ValueError("集計範囲は1行で記載してください。")
        baseline = None
        if args.baseline:
            baseline = subprocess.check_output(
                ["git", "rev-parse", "--verify", "--end-of-options", f"{args.baseline}^{{commit}}"],
                cwd=root, text=True,
            ).strip()
        sources = read_mapping(root, mapping, {mapping, output, TEMPLATE}, baseline)
        report = render_report(TEMPLATE.read_text(encoding="utf-8"), sources, args.scope.strip(), baseline)
        write_report(output, report)
    except (OSError, ValueError, csv.Error, subprocess.CalledProcessError) as error:
        parser.exit(1, f"{error}\n")
    print(f"{len(sources)}ファイル、{sum(source.steps for source in sources)} Step: {output}")


if __name__ == "__main__":
    main()
