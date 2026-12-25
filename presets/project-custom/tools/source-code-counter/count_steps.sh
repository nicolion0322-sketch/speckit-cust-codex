#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C

fail() { printf '%s\n' "$*" >&2; exit 1; }
script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
template=$script_dir/../../templates/source-code-list-template.md
root=.
mapping=
output=
scope=
counter=cloc
baseline=
while (( $# )); do
    case "$1" in
        --help|-h)
            printf 'Usage: bash count_steps.sh [--root DIR] --mapping CSV --output MD --scope TEXT [--cloc COMMAND] [--baseline COMMIT]\n'
            exit 0 ;;
        --root|--mapping|--output|--scope|--cloc|--baseline)
            (( $# >= 2 )) || fail "Missing value for $1"
            case "$1" in
                --root) root=$2 ;;
                --mapping) mapping=$2 ;;
                --output) output=$2 ;;
                --scope) scope=$2 ;;
                --cloc) counter=$2 ;;
                --baseline) baseline=$2 ;;
            esac
            shift 2 ;;
        *) fail "Unknown option: $1" ;;
    esac
done
[[ -n $mapping && -n $output && $scope =~ [^[:space:]] && $scope != *$'\n'* && $scope != *$'\r'* ]] ||
    fail 'Specify --mapping, --output and a non-empty, single-line --scope.'
counter=$(command -v -- "$counter") || fail 'Install cloc or specify its path with --cloc.'
counter=$(realpath -e -- "$counter")
command -v iconv >/dev/null || fail 'Install iconv to decode source files.'
root=$(realpath -e -- "$root")
[[ -d $root ]] || fail 'The project root must be a directory.'
if [[ -n $baseline ]]; then
    baseline=$(git -C "$root" rev-parse --verify --end-of-options "$baseline^{commit}") || fail 'Invalid baseline commit.'
    [[ $baseline =~ ^[a-f0-9]+$ ]] || fail 'Invalid baseline object ID.'
fi
within_root() { [[ $1 == "${root%/}/"* && $1 != "$root" ]]; }
project_path() {
    if [[ $1 = /* ]]; then realpath "$2" -- "$1"
    else realpath "$2" -- "$root/$1"
    fi
}
source_encoding() {
    local name=${1,,}
    case "${name//_/-}" in
        ''|utf-8|utf8) printf '%s\n' UTF-8 ;;
        sjis|shift-jis|cp932|windows-31j) printf '%s\n' CP932 ;;
        euc-jp|eucjp|euc) printf '%s\n' EUC-JP ;;
        *) fail "Unsupported source encoding: $1" ;;
    esac
}
mapping=$(project_path "$mapping" -e)
output=$(project_path "$output" -m)
template=$(realpath -e -- "$template")
within_root "$mapping" && within_root "$output" && [[ $output == *.md && $output != "$mapping" && $output != "$template" ]] ||
    fail 'Use a CSV and a distinct Markdown output path within the project.'

temp_root=$(realpath -e -- "${TMPDIR:-/tmp}")
stage=$(mktemp -d -- "$temp_root/source-code-counter.XXXXXXXX")
output_temp=
cleanup() {
    [[ -z $output_temp ]] || rm -f -- "$output_temp"
    if [[ ${stage%/*} == "${temp_root%/}" && $stage == */source-code-counter.* ]]; then
        rm -r -- "$stage"
    fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

normalize_source() {
    local input=$1 output=$2 encoding=$3 label=$4
    if ! iconv -f "$encoding" -t UTF-8 -- "$input" > "$stage/decoded"; then
        fail "Cannot decode '$label' as $encoding"
    fi
    awk -v encoding="$encoding" '
        NR == 1 && encoding == "UTF-8" { sub(/^\357\273\277/, "") }
        { sub(/\r$/, ""); gsub(/\r/, "\n"); print }
        END { if (!NR) print "" }
    ' "$stage/decoded" > "$output"
}

# Parse single-record CSV, including quoted commas and doubled quotes.
awk '
function fail_row() {
    print "Invalid mapping CSV at line " NR > "/dev/stderr"
    exit 1
}
function append_field(value) {
    gsub(/^[[:space:]]+|[[:space:]]+$/, "", value)
    fields[++count] = value
}
NR == 1 { sub(/^\357\273\277/, "") }
{
    sub(/\r$/, "")
    if (NR > 1 && $0 ~ /^[[:space:]]*$/) next
    count = 0; value = ""; state = ""
    for (i = 1; i <= length($0); i++) {
        char = substr($0, i, 1)
        if (char ~ /[[:cntrl:]]/) fail_row()
        if (state == "quoted") {
            if (char == "\"" && substr($0, i+1, 1) == "\"") { value = value char; i++ }
            else if (char == "\"") state = "closed"
            else value = value char
        } else if (char == ",") {
            append_field(value); value = ""; state = ""
        } else if (char == "\"" && state == "") state = "quoted"
        else if (state == "closed" || char == "\"") fail_row()
        else { value = value char; state = "plain" }
    }
    if (state == "quoted") fail_row()
    append_field(value)
    if (NR == 1) {
        if (count < 3 || count > 6 || fields[1] != "business_id" || fields[2] != "feature_id" ||
            fields[3] != "path" || (count >= 4 && fields[4] != "baseline_path") ||
            (count >= 5 && fields[5] != "encoding") ||
            (count >= 6 && fields[6] != "baseline_encoding")) fail_row()
        width = count
    } else {
        if (count != width || fields[3] == "") fail_row()
        if (fields[1] == "") fields[1] = "未割当"
        if (fields[2] == "") fields[2] = "未割当"
        printf "%s\t%s\t%s\t_%s\t_%s\t_%s\n", fields[1], fields[2], fields[3],
            (width >= 4 ? fields[4] : ""), (width >= 5 ? fields[5] : ""), (width >= 6 ? fields[6] : "")
    }
}
END { if (NR == 0) exit 1 }
' "$mapping" > "$stage/rows.tsv"

: > "$stage/files.txt"
: > "$stage/sources.tsv"
declare -A seen=()
declare -A seen_before=()
index=0
while IFS=$'\t' read -r business feature requested previous current_encoding old_encoding; do
    previous=${previous#_}
    current_encoding=${current_encoding#_}
    old_encoding=${old_encoding#_}
    [[ -n $baseline || ( -z $previous && -z $old_encoding ) ]] ||
        fail 'baseline_path and baseline_encoding require --baseline.'
    old_encoding=$(source_encoding "${old_encoding:-$current_encoding}")
    current_encoding=$(source_encoding "$current_encoding")
    requested=${requested//\\//}
    [[ $requested != /* && $requested != *:* && /$requested/ != */../* ]] ||
        fail "Expected a project-relative source path: $requested"
    source_path=$(project_path "$requested" -m) || fail "Invalid source path: $requested"
    within_root "$source_path" && [[ ( ! -e $source_path || -f $source_path ) && $source_path != "$mapping" &&
        $source_path != "$output" && $source_path != "$template" && ! ${seen["$source_path"]+exists} ]] ||
        fail "Invalid or duplicate source path: $requested"
    seen["$source_path"]=1
    relative=${source_path#"${root%/}/"}
    [[ $relative != *$'\t'* && $relative != *$'\n'* && $relative != *$'\r'* ]] ||
        fail "Control character in resolved path: $requested"
    index=$((index + 1))
    printf -v id '%06d' "$index"
    name=$(printf '%s' "${source_path##*/}" | tr -c '[:alnum:]_.-' '_')
    current=-
    before=-
    if [[ -f $source_path ]]; then
        current=$id/current/$name
        mkdir -p -- "$stage/$id/current"
        normalize_source "$source_path" "$stage/$current" "$current_encoding" "$relative"
        printf '%s\n' "$current" >> "$stage/files.txt"
    fi
    if [[ -n $baseline ]]; then
        old_path=${previous:-$relative}
        old_path=${old_path//\\//}
        [[ $old_path != /* && $old_path != *:* && /$old_path/ != */../* ]] || fail "Invalid baseline path: $old_path"
        old_path=$(project_path "$old_path" -m)
        within_root "$old_path" || fail "Invalid baseline path: $old_path"
        old_path=${old_path#"${root%/}/"}
        old_name=$(printf '%s' "${old_path##*/}" | tr -c '[:alnum:]_.-' '_')
        candidate=$id/before/$old_name
        mkdir -p -- "$stage/$id/before"
        if git -C "$root" cat-file blob "$baseline:$old_path" > "$stage/baseline-source" 2>"$stage/git-error"; then
            [[ ! ${seen_before["$old_path"]+exists} ]] || fail "Duplicate baseline path: $old_path"
            seen_before["$old_path"]=1
            before=$candidate
            normalize_source "$stage/baseline-source" "$stage/$before" "$old_encoding" "$old_path"
            printf '%s\n' "$before" >> "$stage/files.txt"
        elif [[ -n $previous || $current == - ]] ||
             ! grep -Eq 'does not exist|exists on disk|Not a valid object name' "$stage/git-error"; then
            cat "$stage/git-error" >&2
            fail "Cannot read baseline path: $old_path"
        fi
    fi
    [[ $current != - || $before != - ]] || fail "Missing source path: $requested"
    printf '%s\t%s\t%s\t%s\t%s\n' "$current" "$before" "$business" "$feature" "$relative" >> "$stage/sources.tsv"
done < "$stage/rows.tsv"

if (( index )); then
    cloc_args=()
    if [[ -n $baseline ]]; then cloc_args=(--strip-comments=lines --original-dir); fi
    (cd -- "$stage" && "$counter" --by-file --csv --quiet --skip-uniqueness '--skip-archive=.*' \
        --list-file=files.txt --report-file=counts.csv "${cloc_args[@]}")
    [[ -f $stage/counts.csv ]] || fail 'cloc did not create an output file.'
else
    : > "$stage/counts.csv"
fi

# The staged names are ASCII and contain no CSV separators.
awk -F '\t' '
FILENAME == ARGV[1] {
    sub(/\r$/, ""); split($0, row, ",")
    if (row[1] == "language" || row[1] == "SUM") next
    gsub(/\\/, "/", row[2]); sub(/^\.\//, "", row[2])
    if (row[2] in code || row[5] !~ /^[0-9]+$/ || row[1] == "") {
        print "Unexpected cloc result: " $0 > "/dev/stderr"; exit 1
    }
    code[row[2]]=row[5]; language[row[2]]=row[1]
    next
}
{
    if (($1 != "-" && !($1 in code)) || ($2 != "-" && !($2 in code))) {
        print "cloc did not count: " $5 > "/dev/stderr"; exit 1
    }
    printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n", $5, $3, $4, ($1 == "-" ? language[$2] : language[$1]),
        code[$1]+0, code[$2]+0, $1, $2
}
' "$stage/counts.csv" "$stage/sources.tsv" > "$stage/paired.tsv"

: > "$stage/details.tsv"
while IFS=$'\t' read -r name business feature language steps old_steps current before; do
    added=0
    deleted=0
    if [[ -n $baseline ]]; then
        if [[ $before == - || $old_steps == 0 ]]; then added=$steps
        elif [[ $current == - || $steps == 0 ]]; then deleted=$old_steps
        else
            [[ -f $stage/$before.lines && -f $stage/$current.lines ]] || fail "Missing stripped source: $name"
            status=0
            diff_result=$(git diff --no-index --no-ext-diff --no-textconv --ignore-cr-at-eol --text --numstat -- \
                "$stage/$before.lines" "$stage/$current.lines") || status=$?
            (( status <= 1 )) || fail "Cannot compare code: $name"
            if (( status == 1 )); then
                IFS=$'\t' read -r added deleted other <<< "$diff_result"
                [[ $added =~ ^[0-9]+$ && $deleted =~ ^[0-9]+$ ]] || fail "Invalid change count: $name"
            fi
        fi
    fi
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$name" "$business" "$feature" "$language" "$steps" "$added" "$deleted" >> "$stage/details.tsv"
done < "$stage/paired.tsv"
sort -o "$stage/details.tsv" "$stage/details.tsv"

awk -F '\t' -v dir="$stage" -v baseline="$baseline" '
function cell(text) {
    gsub(/&/, "\\&amp;", text); gsub(/</, "\\&lt;", text)
    gsub(/>/, "\\&gt;", text); gsub(/\|/, "\\&#124;", text)
    return "<code>" text "</code>"
}
function sizes(total, added, deleted) {
    if (!baseline) return total " | — | — | —"
    return total " | " added " | " deleted " | " (added+deleted)
}
{
    business[$2,$4]+=$5; feature[$3,$4]+=$5; language[$4]+=$5
    ba[$2,$4]+=$6; bd[$2,$4]+=$7
    fa[$3,$4]+=$6; fd[$3,$4]+=$7
    la[$4]+=$6; ld[$4]+=$7
    count++; total+=$5
    additions+=$6; deletions+=$7
    print "| " cell($2) " | " cell($3) " | " cell($1) " | " cell($4) " | " sizes($5,$6,$7) " |" > (dir "/detail.rows")
}
END {
    if (!count) {
        print "| — | — | " sizes(0,0,0) " |" > (dir "/business.rows")
        print "| — | — | " sizes(0,0,0) " |" > (dir "/feature.rows")
        print "| — | " sizes(0,0,0) " |" > (dir "/language.rows")
        print "| — | — | — | — | " sizes(0,0,0) " |" > (dir "/detail.rows")
    }
    for (key in business) {
        split(key, part, SUBSEP)
        print "| " cell(part[1]) " | " cell(part[2]) " | " sizes(business[key],ba[key],bd[key]) " |" > (dir "/business.rows")
    }
    for (key in feature) {
        split(key, part, SUBSEP)
        print "| " cell(part[1]) " | " cell(part[2]) " | " sizes(feature[key],fa[key],fd[key]) " |" > (dir "/feature.rows")
    }
    for (key in language) print "| " cell(key) " | " sizes(language[key],la[key],ld[key]) " |" > (dir "/language.rows")
    print count+0, total+0, additions+0, deletions+0 > (dir "/totals")
}
' "$stage/details.tsv"
read -r files steps added deleted < "$stage/totals"
change_steps=—
if [[ -n $baseline ]]; then change_steps="追加 $added / 削除 $deleted / 修正 $((added + deleted))"; fi
for table in business feature language; do sort -o "$stage/$table.rows" "$stage/$table.rows"; done

mkdir -p -- "$(dirname -- "$output")"
output_temp=$(mktemp -- "$(dirname -- "$output")/.source-code-list.XXXXXXXX")
COUNTER_SCOPE=$scope awk -v dir="$stage" -v files="$files" -v steps="$steps" \
    -v baseline="${baseline:-指定なし}" -v changes="$change_steps" '
function copy_table(table, line, file) {
    file = dir "/" table ".rows"
    while ((getline line < file) > 0) print line
    close(file)
}
function replace(marker, value, pos) {
    pos = index($0, marker)
    if (pos) $0 = substr($0,1,pos-1) value substr($0,pos+length(marker))
}
BEGIN {
    scope = ENVIRON["COUNTER_SCOPE"]
    gsub(/&/, "\\&amp;", scope); gsub(/</, "\\&lt;", scope); gsub(/>/, "\\&gt;", scope)
}
{ sub(/\r$/, "") }
$0 == "{{BUSINESS_ROWS}}" { copy_table("business"); next }
$0 == "{{FEATURE_ROWS}}" { copy_table("feature"); next }
$0 == "{{LANGUAGE_ROWS}}" { copy_table("language"); next }
$0 == "{{DETAIL_ROWS}}" { copy_table("detail"); next }
{
    replace("{{FILE_COUNT}}", files); replace("{{TOTAL_STEPS}}", steps); replace("{{SCOPE}}", scope)
    replace("{{BASELINE}}", baseline); replace("{{CHANGE_STEPS}}", changes)
    print
}
' "$template" > "$output_temp"
mv -fT -- "$output_temp" "$output"
output_temp=
printf '%s files, %s Step: %s\n' "$files" "$steps" "$output"
