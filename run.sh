#!/bin/bash
# printf-fairy: a tester for 42's ft_printf (subject v12.1).
# Clone it inside your ft_printf repository, then: ./run.sh [-v|--verbose] [-x|--fail-fast] [--log[=FILE]]

# ═════════════════════════════════ fairy core ═════════════════════════════════
# Identical in the four fairy testers (libft, printf, gnl, codexion): display,
# steps, the checks their subjects share, and the parallel test runner.

set -u

# Linux and bash 4.4+ only: stop before anything fails obscurely (macOS ships bash 3.2)
if [[ $(uname -s) != Linux ]] || (( BASH_VERSINFO[0] * 100 + BASH_VERSINFO[1] < 404 )); then
    echo "$0: needs Linux and bash 4.4+, not $(uname -s) and bash $BASH_VERSION" >&2
    exit 2
fi

# Colors on a terminal only, and never with NO_COLOR set (no-color.org)
if [[ -t 1 && -z ${NO_COLOR:-} ]]; then
    RED=$'\033[31m' GREEN=$'\033[32m' YELLOW=$'\033[33m' PINK=$'\033[95m'
    BOLD=$'\033[1m' DIM=$'\033[2m' RESET=$'\033[0m'
else
    RED="" GREEN="" YELLOW="" PINK="" BOLD="" DIM="" RESET=""
fi
COLOR_CODE=$'\e\\[[0-9;]*m'
WIDTH=46                       # banner width; every status word ends there
JOBS=$(nproc 2> /dev/null || echo 4)
TESTER_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
TESTER=$(basename "$TESTER_DIR")
VERBOSE=0 TRACE="" FAIL_FAST="" ARGS="$*"

usage() { echo "usage: $0 [-v|--verbose] [-x|--fail-fast] [--log[=FILE]]"; }
for arg in "$@"; do
    case $arg in
        -v|--verbose) VERBOSE=1 ;;
        -x|--fail-fast) FAIL_FAST=1 ;;
        --log)        TRACE=$TESTER_DIR/trace.log ;;
        --log=?*)     TRACE=${arg#--log=}; [[ $TRACE == /* ]] || TRACE=$PWD/$TRACE ;;
        -h|--help)    usage; exit 0 ;;
        *)            usage >&2; exit 2 ;;
    esac
done

cd "$TESTER_DIR/.." || exit 1
# The trace of --log: what the run shows, with every test as -v shows them
if [[ -n $TRACE ]] && ! { : > "$TRACE"; } 2> /dev/null; then
    echo "$0: cannot write $TRACE" >&2; exit 2
fi
[[ -z $TRACE ]] || exec 3> "$TRACE"
TMP=$(mktemp -d "/tmp/$TESTER.XXXXXX") || exit 1
export FAIRY_STATS=$TMP/stats   # each test binary appends "passed failed warned", a Valgrind run "... vg"
export FAIRY_TESTER_DIR=$TESTER_DIR  # the test binaries tell the project's code from the tester's
export FAIRY_TMP=$TMP               # and from the copies of the project made there
[[ -z $FAIL_FAST ]] || export FAIRY_FAIL_FAST=1   # -x: a test binary stops at its first failure
VG_LOG=$TESTER_DIR/valgrind.log # the full reports of the Valgrind runs that found something
export FAIRY_SANITIZER_LOG=$TESTER/sanitizer.log    # the full sanitizer reports (relative: shown as is)
rm -f "$VG_LOG" "$FAIRY_SANITIZER_LOG"
FAILED=0 WARNED=0 FAILED_STEPS="" START=$(date +%s%N)
SEP=0                           # details printed, a blank line before the next step: 1 terminal, 2 trace
declare -A PIDS

# ---- display -----------------------------------------------------------------
# out <printf args>: prints to the terminal and to the trace, which never has
# colors. TO=term or TO=trace, set for one call, prints to that one only.
out() {
    local s
    printf -v s "$@"
    if [[ ${TO:-} != trace ]]; then [[ -n $RESET ]] || uncolor s; printf '%s' "$s"; fi
    if [[ -n $TRACE && ${TO:-} != term ]]; then uncolor s; printf '%s' "$s" >&3; fi
}
# uncolor <var>: removes the color codes from the variable named (the test
# binaries and norminette always print them)
uncolor() { local -n v_=$1; while [[ $v_ =~ $COLOR_CODE ]]; do v_=${v_//"${BASH_REMATCH[0]}"/}; done; }

# box <color> <text> [emoji]: a WIDTH-wide double-line box, text centered
box() {
    local text=$2 w=${#2} bar l
    [[ -n ${3:-} ]] && text+=" $3" w=$((w + 3))
    printf -v bar '%*s' $((WIDTH - 2)) ''
    l=$(( (WIDTH - 2 - w) / 2 ))
    out '%s╔%s╗\n║%*s%s%*s║\n╚%s╝%s\n' "$1" "${bar// /═}" $l '' "$text" \
        $((WIDTH - 2 - w - l)) '' "${bar// /═}" "$RESET"
}

# step <emoji> <label> opens a step line, after a blank one if the previous step
# printed details (SEP); ok, fail, warn or note closes it with a dot leader and
# a status word ending in column WIDTH. Details go below.
step() {
    [[ -n $FAIL_FAST && $FAILED -eq 1 ]] && exit 1     # -x: no step after a failed one
    (( SEP & 1 )) && TO=term out '\n'
    (( SEP & 2 )) && TO=trace out '\n'
    SEP=0 STEP=$2 STEP_COL=$((${#2} + 4))
    out '%s %s ' "$1" "$2"
}
status() {
    local dots
    printf -v dots '%*s' $((WIDTH - STEP_COL - ${#2} - 1)) ''
    out '%s%s%s %s%s%s\n' "$DIM" "${dots// /.}" "$RESET" "$1" "$2" "$RESET"
}
ok()   { status "$GREEN" Done; }
fail() { FAILED=1 SEP=3 FAILED_STEPS+="${FAILED_STEPS:+, }$STEP"; status "$RED" Failed; }
warn() { WARNED=1 SEP=3; status "$YELLOW" Warning; }
note() { status "$BOLD" "$1"; }
# verdict <issues...>: fails with one line per issue, or succeeds
verdict() { if [[ $# -eq 0 ]]; then ok; else fail; for i in "$@"; do say "$i"; done; fi; }

say() { out '   ↳ %s\n' "$*"; }              # one detail line under a step
quote() {                                   # indents what it reads
    local s
    s=$(sed 's/^/     /')
    [[ -z $s ]] || out '%s\n' "$s"
}

# section <title>: the header of a block of results, as test binaries print it
section() {
    local line n=$((WIDTH - ${#1} - 4))
    printf -v line '%*s' $((n > 3 ? n : 3)) ''
    out '\n%s──%s %s%s%s %s%s%s\n' "$DIM" "$RESET" "$BOLD" "$1" "$RESET" "$DIM" "${line// /─}" "$RESET"
}

# banner <name> [<key> <value>]...: the title box. The trace opens with what
# tells the run apart: date, versions, and the pairs given (BUFFER_SIZE...).
banner() {
    local name=$1
    shift
    if [[ -n $TRACE ]]; then
        TO=trace out '%s trace · %s\n\n' "$TESTER" "$(date '+%Y-%m-%d %H:%M:%S %z')"
        TO=trace out '%-12s %s\n' command "$TESTER/run.sh${ARGS:+ $ARGS}" tester "$(version "$TESTER_DIR")" \
            project "$(version .)" system "$(uname -srm), $JOBS cores" tools "$(tools)" "$@"
    fi
    out '\n'; box "$PINK" "$name" 🧚; out '\n'
}

# version <dir>: the commit of the git repository at dir, and its date
version() {
    local top id
    if ! top=$(git -C "$1" rev-parse --show-toplevel 2> /dev/null); then
        echo "not a git repository"; return
    fi
    # a tester copied into the project, not cloned, has no commit of its own
    [[ $1 != "$TESTER_DIR" || $top == "$TESTER_DIR" ]] || { echo "unknown, not a git clone"; return; }
    id=$(git -C "$1" describe --tags --always 2> /dev/null) || { echo "no commit yet"; return; }
    id+=" ($(git -C "$1" log -1 --format=%cs))"
    git -C "$1" diff --quiet HEAD -- . 2> /dev/null || id+=", uncommitted changes"
    echo "$id"
}

# tools: the versions of the compiler, valgrind and norminette
tools() {
    local t v list=""
    for t in cc valgrind norminette; do
        v=$($t --version 2> /dev/null | head -n 1)
        case $t:$v in cc:*clang*) t="cc (clang)" ;; cc:?*) t="cc (gcc)" ;; esac
        v=$(grep -oE '[0-9]+(\.[0-9]+)+' <<< "$v" | head -n 1)
        list+="${list:+ · }$t ${v:-not found}"
    done
    echo "$list"
}

# ---- end of run: cleanup and verdict -----------------------------------------
clean_project() { :; }
kill_tree() { local c; for c in $(pgrep -P "$1" 2> /dev/null); do kill_tree "$c"; done; kill "$1" 2> /dev/null; }

finish() {
    local rc=$? pid total=0 ko=0 runs=0 bad=0 warned=0 secs counts stopped=$FAIL_FAST
    FAIL_FAST=""                # its own step, Cleanup, must run
    for pid in $(pgrep -P $$ 2> /dev/null); do kill_tree "$pid"; done
    if [[ -n ${ABORT:-} ]]; then
        clean_project; rm -rf "$TMP"
        out '\n%s%s: no verdict.%s\n\n' "$YELLOW" "$ABORT" "$RESET"
        trace_path
        return
    fi
    step 🧹 Cleanup; clean_project; ok
    [[ -f $FAIRY_STATS ]] && read -r total ko runs bad warned < <(awk '{w += $3} $4 == "vg" {vp += $1; vf += $2; next}
        {p += $1; f += $2} END {print p + f, f + 0, vp + vf, vf + 0, w + 0}' "$FAIRY_STATS")
    rm -rf "$TMP"
    secs=$(( ($(date +%s%N) - START) / 10000000 ))
    printf -v secs '%d.%02ds' $((secs / 100)) $((secs % 100))
    out '\n'
    if [[ $FAILED -eq 0 ]]; then
        counts="$total tests"
        [[ $runs -gt 0 ]] && counts+=" and $runs Valgrind run$( ((runs > 1)) && echo s)"
        box "$GREEN" "OH MY, YOU PASSED!"
        out '\n%s✔ %s passed in %s%s\n' "$GREEN" "$counts" "$secs" "$RESET"
    else
        [[ $ko -gt 0 ]] && counts="$ko/$total tests"
        [[ $bad -gt 0 ]] && counts+="${counts:+ and }$bad/$runs Valgrind run$( ((runs > 1)) && echo s)"
        [[ -n $stopped ]] && counts=""      # the runs beside it went on for a while: only luck tells how many failed
        box "$RED" "OH NO... YOU FAILED!"
        out '\n%s✘ %s%s · %s%s\n' "$RED" "$FAILED_STEPS" "${counts:+ · $counts failed}" "$secs" "$RESET"
        [[ -n $stopped ]] && out '%s-x: stopped at the first failure, what came after it did not run%s\n' "$DIM" "$RESET"
    fi
    # Under the green or red line, a step that warned or a test run that reported
    # a warning (a failed run lists them too: the tests count them apart)
    [[ $WARNED -eq 1 || $warned -gt 0 ]] && out '%s⚠ warnings above: not failures, worth a look%s\n' "$YELLOW" "$RESET"
    out '\n'
    trace_path
}
# trace_path: where the trace is, last on the terminal
trace_path() { [[ -z $TRACE ]] || TO=term out '%sfull trace: %s%s\n\n' "$DIM" "${TRACE#"$PWD"/}" "$RESET"; }
trap finish EXIT
trap 'ABORT=Interrupted; exit 130' INT TERM

# ---- requirements ------------------------------------------------------------
# require <tools...>: stops the run, without a verdict, when a tool it cannot
# do without is missing, and says which package installs it. Valgrind and
# norminette only skip their check, with a warning.
require() {
    local t missing=""
    for t in "$@"; do command -v "$t" > /dev/null || missing+=" $t"; done
    [[ -z $missing ]] && return
    step 🧰 Tools; status "$RED" Missing
    say "not found:$missing"
    say "to install:" "$(install_hint $(for t in $missing; do package "$t"; done | sort -u))"
    ABORT="Missing tools"
    exit 2
}
package() {
    case $1 in
        cc|make) echo build-essential ;;
        ar|nm|size) echo binutils ;;
        timeout) echo coreutils ;;
        *) echo "$1" ;;
    esac
}
# install_hint <packages...>: the command on Debian and Ubuntu, as on 42's machines
install_hint() {
    if command -v apt-get > /dev/null; then echo "sudo apt install $*"; else echo "$* (Debian package names)"; fi
}

# ---- background jobs ---------------------------------------------------------
# job <name> <cmd...>: runs cmd in the background, at most JOBS at once. Its
# output lands in $TMP/<name>.log, its exit status in $TMP/<name>.rc; cmd
# finds its name in JOB. run_queue shows the output, to the trace too.
job() {
    local name=$1
    shift
    while [[ $(jobs -rp | wc -l) -ge $JOBS ]]; do wait -n; done
    { JOB=$name TRACE=""; "$@" > "$TMP/$name.log" 2>&1 3>&-; echo $? > "$TMP/$name.rc"; } &
    PIDS[$name]=$!
}
await() { local n; for n in "$@"; do wait "${PIDS[$n]}" 2> /dev/null; done; }
rc() { cat "$TMP/$1.rc" 2> /dev/null || echo 1; }

# ---- checks shared by the subjects -------------------------------------------
in_git() { git rev-parse --is-inside-work-tree > /dev/null 2>&1; }

# local_test <file>: a .c with an active main() (comments do not count: a test
# main left in a comment is common) that the project does not build, hence a
# local test. A Makefile in the file's folder or above names what is built;
# $KEEP names the files of a project without Makefile. A main() left active in
# a library source is a defect, not a test: the file stays graded.
local_test() {
    local base=${1##*/} dir=${1%/*}
    [[ $dir == "$1" ]] && dir=.
    [[ " ${KEEP:-} " == *" $1 "* ]] && return 1
    while grep -qswF -e "$base" -e "${base%.c}" "$dir/Makefile" && return 1; [[ $dir != . ]]; do
        [[ $dir == */* ]] && dir=${dir%/*} || dir=.
    done
    { perl -0777 -pe 's{/\*.*?\*/}{ }gs; s{//[^\n]*}{}g' "$1" 2> /dev/null || cat "$1"; } \
        | grep -qE '^[[:space:]]*int[[:space:]]+main[[:space:]]*\('
}

# sources: the .c and .h files a grader gets. In a git repository that already
# tracks some: the tracked ones still on disk (a local main.c is fine).
# Otherwise all, but the local tests.
sources() {
    local files=""
    in_git && files=$(git ls-files -- '*.c' '*.h' | grep -v "^$TESTER/" \
        | while read -r f; do [[ -f $f ]] && echo "$f"; done)
    [[ -z $files ]] && files=$(find . -path "./$TESTER" -prune -o -type f \( -name '*.c' -o -name '*.h' \) -print \
        | sed 's|^\./||' | sort | while read -r f; do [[ $f == *.c ]] && local_test "$f" || echo "$f"; done)
    [[ -n $files ]] && printf '%s\n' "$files"
}

# report_untracked <pathspecs...>: warns about the project files git would not
# hand to the grader, and about those deleted but still committed. Outside git,
# about the local tests that sources() leaves out. Returns 1 when there is none.
report_untracked() {
    local new old
    if ! in_git; then
        new=$(find . -path "./$TESTER" -prune -o -type f -name '*.c' -print | sed 's|^\./||' | sort \
            | while read -r f; do local_test "$f" && echo "$f"; done | xargs)
        [[ -n $new ]] || return 1
        warn; say "not a git repository: left out as local tests, they define main() and nothing builds them: $new"
        return
    fi
    new=$(git ls-files -o --exclude-standard -- "$@" | grep -v "^$TESTER/" | xargs)
    old=$(git ls-files -d -- Makefile README.md '*.c' '*.h' | grep -v "^$TESTER/" | xargs)
    [[ -n $new$old ]] || return 1
    warn
    [[ -z $new ]] || say "not committed, hence not graded: $new"
    [[ -z $old ]] || say "deleted but still committed, hence graded: $old"
}

# Norminette starts in the background at once: it is the slowest check.
norm_start() { [[ -n $(sources) ]] && job norm norminette $(sources); }
check_norm() {
    step 📝 Norm
    await norm
    if ! command -v norminette > /dev/null; then
        warn; say "norminette not found: the norm was NOT checked"
        say "to install it: pipx install norminette"
    elif [[ -z $(sources) ]]; then
        fail; say "no .c or .h file to check"
    elif [[ $(rc norm) -eq 0 ]]; then
        ok
    else
        fail
        grep -Ev 'OK!$|^Setting locale' "$TMP/norm.log" \
            | awk 'NR <= 20; END {if (NR > 20) print "… " NR - 20 " more lines"}' | quote
    fi
}

# in_english <file>: are one word in 25 or more among the commonest of English?
# Its prose has one in ten at least, other languages next to none. Code and the
# subject's first line do not count; under 50 words, it cannot be told: yes.
in_english() {
    awk '/^[ \t]*(```|~~~)/ {f = !f; next} f || /This project has been created/ {next}
        {gsub(/`[^`]*`|<[^>]*>|https?:[^ )]*/, " "); print tolower($0)}' "$1" | tr -cs 'a-z' '\n' \
        | awk '/^(the|of|and|to|with|that|this|each|when|from|are)$/ {e++} /./ {n++} END {exit !(n < 50 || e * 25 >= n)}'
}

# check_readme [english]: README.md as the subjects describe it. A missing one
# fails; its shape only warns, and only on what a pattern can tell for sure, so
# a README in any language passes: a first line that is not the English
# sentence may be its translation, of which only the italics and the "42"
# are checked, and sections not named in English are counted. With "english",
# as Codexion and Philosophers ask, another language warns, and the first line
# must be the sentence of the subject, word for word.
check_readme() {
    local issues=() readme=README.md top first text italic=0 n missing=() s english=0 named=0
    local sentence='^This project has been created as part of the 42 curriculum by [[:alnum:]-]+(, [[:alnum:]-]+)*\.?$'
    step 📖 README
    # the root of the git repository may be above the project
    if [[ ! -f $readme ]] && top=$(git rev-parse --show-toplevel 2>/dev/null) && [[ -f $top/README.md ]]; then
        readme=$top/README.md
    fi
    if [[ ! -f $readme ]]; then
        fail
        s=$(ls -d [Rr][Ee][Aa][Dd][Mm][Ee].[Mm][Dd] 2>/dev/null | head -n 1)
        if [[ -n $s ]]; then say "$s found, but the subject asks for README.md"; else say "no README.md at the root of the repository"; fi
        return
    fi
    [[ ${1:-} == english ]] && english=1 named=1
    # told once: the sections are then checked as in any language
    if [[ $english -eq 1 ]] && ! in_english "$readme"; then
        issues+=("not written in English: the subject asks for it")
        named=0
    fi
    # the first line with text, without a quote mark, a line break or HTML
    # wrappers: none of them changes how it shows
    first=$(sed $'1s/^\xEF\xBB\xBF//; s/\r$//' "$readme" | grep -m 1 '[^[:space:]]' \
        | sed -E 's/^[[:space:]]*(>[[:space:]]*)?//; s#[[:space:]]*(<br */?>|\\)?[[:space:]]*$##I
            :a; s#^<(p|div|span|sub|sup|center)( [^>]*)?>[[:space:]]*##I; s#[[:space:]]*</(p|div|span|sub|sup|center)>$##I; ta')
    # *x*, ***x***, **_x_**, _x_, ___x___, <i>x</i> or <em>x</em>, but not **bold**
    grep -qiE '^(\*[^*](.*[^*])?\*|\*\*\*.+\*\*\*|\*\*_.+_\*\*|_[^_](.*[^_])?_|___.+___|__\*.+\*__|<(i|em)>.*</(i|em)>)\.?$' <<< "$first" && italic=1
    text=$(sed -E 's#^(\*+|_+|<(i|em)>)+##I; s#(\*+|_+|</(i|em)>)+\.?$##I; s/[[:space:]]+/ /g' <<< "$first")
    if [[ $english -eq 1 ]]; then
        # as it shows: without the link or the emphasis a login may have
        s=$(sed -E 's/\[([^]]*)\]\([^)]*\)/\1/g; s#</?a( [^>]*)?>##gI; s/[*_`]//g' <<< "$text")
        if [[ $first != *'<login'* && ! $s =~ $sentence ]]; then
            issues+=("first line, in italics and word for word: *This project has been created as part of the 42 curriculum by <login1>[, <login2>...].*")
            italic=1
        fi
    elif grep -qi '^This project' <<< "$text"; then
        grep -qiE "^This project has been created as part of (the )?42[^ ]*( [^ ]+)? curriculum by [^ ]" <<< "$text" \
            || issues+=("first line: should read *This project has been created as part of the 42 curriculum by <login>*")
    elif [[ $text != *42* || $first == '#'* ]] || [[ $italic -eq 0 && ${#text} -lt 25 ]]; then
        issues+=("first line, in italics: *This project has been created as part of the 42 curriculum by <login>*, or its translation")
        italic=1
    fi
    [[ $italic -eq 0 ]] && issues+=("first line: not in italics, write it *like this*")
    [[ $first == *'<login'* ]] && issues+=("first line: replace <login1>, <login2>... with your login")
    for s in Description Instructions Res+ources; do
        grep -qiE "^\s*(#+|[*_]{1,2}|<h[1-6][^>]*>).*$s" "$readme" || missing+=("${s/s+/s}")
    done
    if [[ ${#missing[@]} -gt 0 && $named -eq 1 ]]; then
        printf -v s '%s, ' "${missing[@]}"
        issues+=("no ${s%, } section")
    elif [[ ${#missing[@]} -gt 0 ]]; then
        # headings in #, HTML, bold or underlined, outside code blocks
        n=$(awk '{sub(/\r$/, "")} /^[ \t]*(```|~~~)/ {f = !f; prev = ""; next} f {next}
            /^ ? ? ?#+[ \t]+[^ \t]/ || /^[ \t]*<[hH][1-6][ >]/ || /^[ \t]*(\*\*|__)[^*_].*(\*\*|__)[ \t]*:?[ \t]*$/ {n++}
            /^ ? ? ?(=+|-+)[ \t]*$/ && prev ~ /[^ \t]/ && prev !~ /^[ \t]*([-*+>]|[0-9]+\.)/ {n++}
            {prev = $0} END {print n + 0}' "$readme")
        printf -v s '%s, ' "${missing[@]}"
        [[ $n -lt 3 ]] && issues+=("no ${s%, } section, nor three sections in another language")
    fi
    # AI and IA only in capitals, as with -i the French "j'ai" would count;
    # ASCII bounds, as \b sees no edge between "AI" and a Japanese letter
    grep -qE '(^|[^A-Za-z])(AI|A\.I\.|IA|KI|LLMs?|GPT)([^A-Za-z]|$)' "$readme" \
        || grep -qiE 'artificial intelligence|intelligence artificielle|inteligencia artificial|inteligência artificial|intelligenza artificiale|künstliche intelligenz|kunstmatige intelligentie|sztuczn|yapay zek|искусствен|нейросет|ИИ|人工智能|人工知能|인공지능|الذكاء الاصطناعي|ปัญญาประดิษฐ์|chatgpt|openai|claude|anthropic|copilot|gemini|mistral|deepseek|perplexity' "$readme" \
        || issues+=("Resources: say how AI was used, for which tasks and parts")
    if [[ ${#issues[@]} -eq 0 ]]; then
        ok
    else
        warn; for s in "${issues[@]}"; do say "$s"; done
    fi
}

# emitted <symbol>: a call the compiler emits on its own (array initializer,
# struct copy, stack protector), never written in the sources (comments aside)
emitted() {
    [[ -f $TMP/code ]] || sources | grep '\.c$' | xargs -r cat \
        | { perl -0777 -pe 's{/\*.*?\*/}{ }gs; s{//[^\n]*}{}g' 2> /dev/null || cat; } > "$TMP/code"
    [[ $1 =~ ^(memset|memcpy|memmove|__stack_chk_fail|_GLOBAL_OFFSET_TABLE_)$ ]] && ! grep -qw -- "$1" "$TMP/code"
}

# ---- AddressSanitizer --------------------------------------------------------
# In the functional tests it catches overflows and uses after free where they
# happen, crash or not. Leaks stay Valgrind's: it cannot run a sanitized
# binary. asan_start tries ASan in the background; asan_ready sets ASAN to its
# flags, or empty, with a warning once, when it does not work here.
ASAN_FLAGS="-fsanitize=address -fno-omit-frame-pointer"
export ASAN_OPTIONS=detect_leaks=0:allocator_may_return_null=1
asan_start() {
    printf 'int main(void) { return 0; }\n' > "$TMP/probe.c"
    job asan sh -c "cc $ASAN_FLAGS '$TMP/probe.c' -o '$TMP/probe' && timeout 10 '$TMP/probe'"
}
asan_ready() {
    await asan
    ASAN=$ASAN_FLAGS
    [[ $(rc asan) -eq 0 ]] && return
    ASAN=""
    [[ -n ${ASAN_SAID:-} ]] && return
    ASAN_SAID=1
    step 🧯 AddressSanitizer
    warn; say "does not work here: memory errors are caught only when they crash"
    head -n 1 "$TMP/asan.log" | cut -c 1-100 | quote
    # built but stopped: older ASan versions fail on kernels with more ASLR entropy
    [[ -x $TMP/probe ]] && say "if the kernel is recent: sudo sysctl vm.mmap_rnd_bits=28"
}

# ---- Valgrind ----------------------------------------------------------------
# Without the debug symbols of the C library, it may not start, or accuse
# correct code. valgrind_start tries it in the background; valgrind_ready sets
# VALGRIND: 0 when it works, 127 when it is not there.
valgrind_start() { job valgrind valgrind --error-exitcode=1 true; }
valgrind_ready() { await valgrind; VALGRIND=$(rc valgrind); }

# ---- test runs ---------------------------------------------------------------
# died <status>: why a run under timeout ended badly
died() {
    if [[ $1 -eq 124 ]]; then echo "timed out"
    elif [[ $1 -gt 128 ]]; then echo "crashed: SIG$(kill -l $(($1 - 128)) 2> /dev/null)"
    else echo "exited with status $1"; fi
}

# big_static <binary>: static data of a GB or more may not load at all on a
# machine with less memory than the one that built it: say so
big_static() {
    local gb
    gb=$(size "$1" 2> /dev/null | awk 'NR == 2 && $2 + $3 >= 2^30 {printf "%.1f", ($2 + $3) / 2^30}')
    [[ -z $gb ]] || say "static data of $gb GB: if this machine cannot map it, the program dies before it runs"
}

# tests <title> <binary>: a test binary prints the sections that did not pass
# and exits 0, 1 (failure) or 2 (warnings). Anything else is reported here.
tests() {
    local rc
    # A group, not a subshell: the "Segmentation fault" notice when the binary is killed is the
    # shell's own, only a redirect of the shell itself hides it
    { timeout --foreground 600 "$2" 2>&1; } 2> /dev/null
    rc=$?
    [[ $rc -le 2 ]] && return $rc
    section "$1"
    say "$(died $rc)"
    [[ $rc -eq 124 ]] || big_static "$2"
    if [[ -n ${LENIENT:-} ]]; then echo "1 0 1" >> "$FAIRY_STATS"; return 2; fi
    echo "0 1 0" >> "$FAIRY_STATS"
    return 1
}

# memcheck <title> <binary> [args...]: runs it under Valgrind, where VG_LEAKS
# are the leak kinds that fail. The report is never printed, -v included: its
# issues go to $TMP/$JOB.vg for vg_summary, the report itself to valgrind.log.
memcheck() {
    local log=$TMP/vg.$BASHPID rc note="" mode=KO
    echo "$1" > "$TMP/$JOB.vgt"
    if [[ $VALGRIND -ne 0 ]]; then      # vg_summary says it once
        echo "0 0 1 vg" >> "$FAIRY_STATS"
        return 2
    fi
    : > "$TMP/$JOB.vg"
    # --fullpath-after= (empty): full source paths, to tell the project's code from the tester's
    { timeout --foreground 30 valgrind --leak-check=full --show-leak-kinds=all \
        --errors-for-leak-kinds="$VG_LEAKS" --error-exitcode=42 --track-origins=yes \
        --fullpath-after= --log-file="$log" "${@:2}" > /dev/null 2>&1; } 2> /dev/null   # a group: see tests()
    rc=$?
    if [[ $rc -ne 0 ]] && grep -q "very large text, data or bss" "$log"; then
        rc=2 mode="" note="Valgrind cannot load it (huge static data): leaks NOT checked"
    elif [[ $rc -eq 0 ]] && grep -qE "(still reachable|possibly lost): [1-9]" "$log"; then
        rc=2 mode=HELD
    elif [[ $rc -ne 0 && $rc -ne 42 ]]; then
        note=$(died $rc) rc=1
    elif [[ $rc -eq 42 ]]; then
        rc=1
    fi
    [[ $rc -eq 1 && -n ${LENIENT:-} ]] && rc=2 mode=WARN
    echo "$((rc != 1)) $((rc == 1)) $((rc == 2)) vg" >> "$FAIRY_STATS"
    [[ $rc -eq 0 ]] && return 0
    vg_clean < "$log" > "$TMP/$JOB.vgraw"
    [[ -n $mode ]] && vg_records "$1" "$mode" < "$TMP/$JOB.vgraw" > "$TMP/$JOB.vg"
    # a crash Valgrind located shows in the summary, where it happened
    [[ $note == crashed* ]] && grep -q $'\tcrashed (' "$TMP/$JOB.vg" && note=""
    if [[ -n $note ]]; then
        section "valgrind · $1"
        say "$note"
    fi
    return $rc
}

# vg_clean: a Valgrind report without its banner, pid prefixes and hints
vg_clean() {
    sed -E 's/^==[0-9]+== ?//' | awk '
        /^If you believe this happened/ {skip = 1} skip {skip = !/stack size used/; next}
        /^(Memcheck,|Copyright|Using Valgrind|Command:|Parent PID:)/ || /rerun with/ {next}
        /^$/ {if (!blank++ && shown) print; next} {blank = 0; shown = 1; print}'
}

# vg_records <title> <mode>: one tab-separated line per issue of a cleaned
# report: status, leak (1) or error (0), what, its first frame in the project's
# code, the caller there, a detail, bytes, blocks, run title, test (the tester
# function main called). KO keeps the failures, WARN makes them warnings (a
# lenient run), HELD keeps the memory held at exit.
vg_records() {
    local k fails=""
    for k in ${VG_LEAKS//,/ }; do
        case $k in
            all)       fails+="|definitely|indirectly|possibly|reachable" ;;
            definite)  fails+="|definitely" ;;
            indirect)  fails+="|indirectly" ;;
            possible)  fails+="|possibly" ;;
            reachable) fails+="|reachable" ;;
        esac
    done
    awk -v title="$1" -v mode="$2" -v fails="(${fails#|})" -v tdir="$TESTER_DIR" -v pdir="$PWD" -v tmp="$TMP" '
    # frame: "code" (the project, or its copy built with -g), "tester" or "lib";
    # sets fn, and at, the frame as shown
    function frame(line,    s, loc, file, i) {
        s = line; sub(/^ +(at|by) 0x[0-9A-Fa-f]+: /, "", s)
        fn = s; loc = ""
        # "fn (/path/f.c:12)" or "fn (in /path/lib.so)": a path may hold spaces and parentheses
        if ((i = index(s, " (/")) || (i = index(s, " (in /"))) { fn = substr(s, 1, i - 1); loc = substr(s, i + 2, length(s) - i - 2) }
        at = fn
        if (loc ~ /^in /) return index(substr(loc, 4), tmp "/") == 1 ? "code" : "lib"   # no debug info
        if (loc !~ /:[0-9]+$/) return "lib"
        file = loc; sub(/:[0-9]+$/, "", file)
        if (index(file, tdir "/") == 1) return "tester"
        if (index(file, pdir "/") == 1) loc = substr(loc, length(pdir) + 2)
        else if (index(file, tmp "/") == 1) { loc = substr(loc, length(tmp) + 2); sub(/^[^\/]+\//, "", loc) }
        else return "lib"
        at = fn " (" loc ")"
        return "code"
    }
    function reset() {
        kind = what = site = sitefn = caller = prev = test = detail = innersite = first = bytes = blocks = ""
        n = inner = 0
    }
    function flush(    fail, st) {
        if (kind != "" && n > 0) {
            fail = kind == "error" || what ~ fails
            st = mode == "HELD" ? (fail ? "" : "WARN") : (!fail ? "" : mode == "WARN" ? "WARN" : "KO")
            if (detail != "" && innersite != "")
                detail = detail (detail ~ /(alloc|free)'"'"'d$/ ? " by " : detail ~ / at$/ ? " " : ", in ") innersite
            if (what ~ /^Process terminating with default action of signal/) {
                what = "crashed (" (match(what, /\(SIG[A-Z]+\)/) ? substr(what, RSTART + 1, RLENGTH - 2) : "signal") ")"
                if (detail ~ /at address 0x0$/) detail = "on a NULL pointer"
            }
            if (st != "")
                printf "%s\t%d\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n", st, kind == "leak", what,
                    site != "" ? site : "=" first, caller, detail, bytes, blocks, title, test   # "=": not the project
        }
        reset()
    }
    BEGIN { reset() }
    /^[0-9,]+ (\([^)]*\) )?bytes in [0-9,]+ blocks are .* in loss record/ {
        flush(); kind = "leak"
        bytes = $1; gsub(/,/, "", bytes)
        match($0, /in [0-9,]+ blocks/); blocks = substr($0, RSTART + 3, RLENGTH - 10); gsub(/,/, "", blocks)
        what = $0; sub(/.* blocks are /, "", what); sub(/ in loss record.*/, "", what)
        next
    }
    /^ +(at|by) 0x/ {
        if (kind == "") next
        c = frame($0)
        if (inner) { if (c == "code" && innersite == "") innersite = at; next }
        n++
        if (first == "" && c != "lib" && fn !~ /^__wrap_/) first = at
        if (c == "code") {
            prev = ""
            if (site == "") { site = at; sitefn = fn }
            else if (caller == "" && fn != sitefn) caller = at
        } else if (c == "tester") {
            if (fn == "main") { if (test == "") test = prev }
            else if (fn !~ /^__wrap_/) prev = fn
        }
        next
    }
    /^ {1,2}[^ ]/ {                     # a detail: before the stack, or the start of a second one
        if (kind == "") next
        s = $0; sub(/^ +/, "", s); sub(/^Address 0x[0-9A-Fa-f]+ is /, "", s)
        if (s ~ /^not stack.d, malloc.d or \(recently\) free.d/) s = "the address is not allocated memory (NULL, garbage, or freed long ago)"
        if (n == 0) detail = s
        else if (!inner) { inner = 1; if (detail == "") detail = s }
        next
    }
    /^$/ { flush(); next }
    /^[^ ]/ { flush(); kind = "error"; what = $0 }
    END { flush() }'
}

# vg_summary <runs...>: one section for the Valgrind runs of a list. An issue
# found by several runs or tests shows once, where it starts in the project's
# code; the full reports go to valgrind.log. -v and the trace show every
# issue, and the clean runs in one line.
vg_summary() {
    local name total=0 files=() clean=""
    for name in "$@"; do
        [[ -f $TMP/$name.vgt ]] || continue
        total=$((total + 1))
        if [[ ! -s $TMP/$name.vg ]]; then
            clean+="${clean:+$'\034'}$(cat "$TMP/$name.vgt")"
            continue
        fi
        files+=("$TMP/$name.vg")
        { printf '═══ %s\n\n' "$(cat "$TMP/$name.vgt")"; cat "$TMP/$name.vgraw"; echo; } >> "$VG_LOG"
    done
    [[ $total -eq 0 ]] && return
    if [[ $VALGRIND -ne 0 ]]; then
        section "valgrind"
        if [[ $VALGRIND -eq 127 ]]; then
            say "valgrind not found: leaks NOT checked"
            say "to install it: $(install_hint valgrind)"
        else
            say "valgrind does not work here: leaks NOT checked"
            if grep -q "function redirection" "$TMP/valgrind.log"; then
                say "it needs the debug symbols of the C library: $(install_hint libc6-dbg)"
            else
                tail -n 3 "$TMP/valgrind.log" | cut -c 1-100 | quote
            fi
        fi
        SEP=3
        return
    fi
    if [[ ${#files[@]} -gt 0 || $VERBOSE -eq 1 ]]; then TO=term vg_report "$VERBOSE"; SEP=$((SEP | 1)); fi
    if [[ -n $TRACE ]]; then TO=trace vg_report 1; SEP=$((SEP | 2)); fi
}

# vg_report <verbose>: the section of vg_summary, from its total, files and clean
vg_report() {
    local report
    report=$(awk -F '\t' -v total="$total" -v logf="$TESTER/valgrind.log" -v clean="$clean" -v verbose="$1" \
        -v green="$GREEN" -v red="$RED" -v yellow="$YELLOW" -v dim="$DIM" -v reset="$RESET" '
    function add(list, item,    i, n, a) {         # a list without duplicates
        if (item == "") return list
        n = split(list, a, SUBSEP)
        for (i = 1; i <= n; i++) if (a[i] == item) return list
        return list == "" ? item : list SUBSEP item
    }
    function join(list, max,    i, n, a, s) {
        n = split(list, a, SUBSEP)
        for (i = 1; i <= n && i <= max; i++) s = s (i > 1 ? ", " : "") a[i]
        return n > max ? s ", …" : s
    }
    function commas(x,    s, r) {
        s = sprintf("%.0f", x)
        while (length(s) > 3) { r = "," substr(s, length(s) - 2) r; s = substr(s, 1, length(s) - 3) }
        return s r
    }
    function plural(x, word) { return commas(x) " " word (x == 1 ? "" : "s") }
    # runs: "leak_tests · BUFFER_SIZE=1", "leak_tests · BUFFER_SIZE=42" read
    # "leak_tests · BUFFER_SIZE=1, 42"
    function runs(list,    i, n, a, k, v, key, heads, vals) {
        n = split(list, a, SUBSEP)
        for (i = 1; i <= n; i++) {
            if (!match(a[i], / · [^ =]+=[^ ]+$/)) return join(list, 4)
            # cut with sub(), not offsets: " · " is 3 characters to gawk, 4 bytes to mawk
            k = substr(a[i], RSTART); sub(/^ · /, "", k)
            v = k; sub(/^[^=]*=/, "", v); sub(/=.*/, "", k)
            if (key != "" && k != key) return join(list, 4)
            key = k
            heads = add(heads, substr(a[i], 1, RSTART - 1))
            vals = add(vals, v)
        }
        return join(heads, 4) " · " key "=" join(vals, 6)
    }
    function rank(k) { return (st[k] == "KO" ? 0 : 2) + leak[k] }
    {
        k = $1 SUBSEP $2 SUBSEP $3 SUBSEP $4
        if (!(k in st)) { order[++ng] = k; st[k] = $1; leak[k] = $2; what[k] = $3; site[k] = $4; detail[k] = $6 }
        callers[k] = add(callers[k], $5); bytes[k] += $7; blocks[k] += $8
        rl[k] = add(rl[k], $9); tl[k] = add(tl[k], $10)
    }
    END {
        # A crash at the site of an invalid access ends that error: one entry
        for (i = 1; i <= ng; i++) {
            k = order[i]
            if (what[k] !~ /^crashed \(/) continue
            for (j = 1; j <= ng; j++) {
                a = order[j]
                if (a != k && !leak[a] && st[a] == st[k] && site[a] == site[k] && what[a] !~ /^crashed \(|, then crashed/) {
                    what[a] = what[a] ", then " what[k]; gone[k] = 1; break
                }
            }
        }
        for (i = 1; i <= ng; i++) if (!gone[order[i]]) order[++n2] = order[i]
        ng = n2
        for (i = 2; i <= ng; i++)       # errors first, then leaks, the biggest first; failures before warnings
            for (j = i; j > 1; j--) {
                a = order[j - 1]; b = order[j]
                if (rank(a) < rank(b) || (rank(a) == rank(b) && bytes[a] >= bytes[b])) break
                order[j - 1] = b; order[j] = a
            }
        for (i = 1; i <= ng; i++) if (st[order[i]] == "KO") nko++; else nw++
        nbad = total - (clean == "" ? 0 : split(clean, cl, SUBSEP))
        s = nko ? plural(nko, "issue") : ""
        if (nw) s = s (s != "" ? ", " : "") plural(nw, "warning")
        if (ng) print "valgrind · " s " in " nbad " of " plural(total, "run")
        else print "valgrind · no issue in " plural(total, "run")
        if (verbose && clean != "") printf "%s[OK]%s nothing found in %s\n", green, reset, runs(clean)
        max = verbose ? ng : 5
        for (i = 1; i <= ng && i <= max; i++) {
            k = order[i]
            printf "%s[%s]%s %s", st[k] == "KO" ? red : yellow, st[k], reset, what[k]
            if (leak[k]) {
                printf ": %s in %s", plural(bytes[k], "byte"), plural(blocks[k], "block")
                if (st[k] == "WARN" && what[k] !~ /definitely|indirectly/) printf " (held at exit: not a leak for Valgrind, worth freeing)"
                if (site[k] ~ /^=/) printf "\n     ↳ allocated by the tester (%s), for the project to free\n", substr(site[k], 2)
                else printf "\n     ↳ allocated at %s\n", site[k]
            } else if (site[k] ~ /^=/)
                printf "\n     ↳ seen in the tester (%s), on memory your code handled\n", substr(site[k], 2)
            else
                printf "\n     ↳ at %s\n", site[k]
            if (callers[k] != "") printf "       called from %s\n", join(callers[k], 3)
            if (detail[k] != "") printf "       %s\n", detail[k]
            printf "       in %s\n", runs(rl[k])
            if (tl[k] != "") printf "       tests: %s\n", join(tl[k], 4)
        }
        if (ng > max) printf "     … %d more in the full reports (or with -v)\n", ng - max
        if (ng) printf "     %sfull reports: %s%s\n", dim, logf, reset
    }' "${files[@]:-/dev/null}" 2> /dev/null)
    if [[ $report != valgrind* ]]; then     # never hide a failure behind a broken summary
        section valgrind; say "issues found, see $TESTER/valgrind.log"; return
    fi
    section "${report%%$'\n'*}"
    [[ $report != *$'\n'* ]] || out '%s\n' "${report#*$'\n'}"
}

# lenient <cmd...>: runs tests or memcheck where a failure only warns
# (outside the subject, or debatable)
lenient() { LENIENT=1 "$@"; }

# queue <list> <name> <cmd...>: starts a run in the background, in a named
# list. run_queue <list> waits for the list, closes the step with the worst
# status and prints the reports in order, -v's view of them to the trace.
queue() { local list=$1; shift; eval "Q_$list+=(\"\$1\")"; job "$@"; }
run_queue() {
    local -n runs=Q_$1
    local name worst=0 code
    [[ -n $FAIL_FAST ]] && for name in "${runs[@]}"; do       # -x: the first run
        await "$name"                                          # that fails ends it
        [[ $(rc "$name") -eq 1 ]] || continue
        fail; for code in "${runs[@]}"; do show "$TMP/$code.log"; [[ $code == "$name" ]] && exit 1; done
    done
    await "${runs[@]}"
    for name in "${runs[@]}"; do
        code=$(rc "$name")
        if [[ $code -eq 2 ]]; then [[ $worst -eq 0 ]] && worst=2; elif [[ $code -ne 0 ]]; then worst=1; fi
    done
    case $worst in 0) ok ;; 2) warn ;; *) fail ;; esac
    for name in "${runs[@]}"; do show "$TMP/$name.log"; done
    vg_summary "${runs[@]}"
}

# show <log>: a test run's output, in the view of the terminal and in that of
# the trace. The test binaries print every test, and tag the lines -v shows
# alone with \x01, those it does not show with \x02.
show() {
    local s
    s=$(view "$VERBOSE" < "$1")
    if [[ -n $s ]]; then TO=term out '%s\n' "$s"; SEP=$((SEP | 1)); fi
    [[ -n $TRACE ]] || return 0
    s=$(view 1 < "$1")
    if [[ -n $s ]]; then TO=trace out '%s\n' "$s"; SEP=$((SEP | 2)); fi
}
view() { if [[ $1 -eq 1 ]]; then sed '/^\x02/d; s/^\x01//'; else sed '/^\x01/d; s/^\x02//' | fold_same; fi; }

# fold_same: the terminal's view without the tests whose first reason (their
# ↳ or ⚠ line) repeats an earlier test's: that one says how many more there
# are, and names three. A section left empty goes too; -v and the trace keep
# every test.
fold_same() {
    awk -v dim="$DIM" -v reset="$RESET" '
    function plain(s) { gsub(/\033\[[0-9;]*m/, "", s); return s }
    function same(k,   n, j, names, s) {
        n = split(substr(list[k], 2), names, SUBSEP)
        s = sprintf("     %s… the same in %d more test%s%s%s\n", dim, more[k], more[k] > 1 ? "s" : "",
            more[k] > n ? " (-v shows each), such as:" : ":", reset)
        for (j = 1; j <= n; j++) s = s sprintf("       %s%s%s\n", dim, names[j], reset)
        return s
    }
    function flush() { if (filled) printf "%s%s", head, body; head = body = ""; filled = 0 }
    {
        line[NR] = $0; p = plain($0)
        if (p ~ /^── /) { sec = p; sub(/^── /, "", sec); if (index(sec, " ──")) sec = substr(sec, 1, index(sec, " ──") - 1) }
        if (p ~ /^\[(OK|KO|WARN)\] /) { b = NR; name[b] = p; sub(/^[^ ]* /, "", name[b]); tag[b] = substr(p, 2, 2); in_sec[b] = sec }
        else if (b && p ~ /^     /) { if (!(b in why) && p ~ /^     (↳|⚠) /) why[b] = tag[b] SUBSEP p }
        else b = 0
        blk[NR] = b
    }
    END {
        for (i = 1; i <= NR; i++) {
            if (!(i in why)) continue
            k = why[i]
            if (!(k in first)) { first[k] = i; continue }
            hide[i] = 1; more[k]++
            n = name[i] (in_sec[i] != in_sec[first[k]] ? " (in " in_sec[i] ")" : "")
            if (shown[k] < 3 && !index(list[k] SUBSEP, SUBSEP n SUBSEP)) { list[k] = list[k] SUBSEP n; shown[k]++ }
        }
        for (i = 1; i <= NR; i++) {
            p = plain(line[i])
            if (p == "" && i < NR && plain(line[i + 1]) ~ /^── /) { flush(); head = line[i] "\n"; inhead = 1; continue }
            if (p ~ /^── /) { if (!inhead) flush(); head = head line[i] "\n"; inhead = 0; continue }
            inhead = 0; b = blk[i]
            if (b in hide) continue
            body = body line[i] "\n"; if (p != "") filled = 1
            if ((b in why) && first[why[b]] == b && more[why[b]] && (i == NR || blk[i + 1] != b)) body = body same(why[b])
        }
        flush()
    }'
}

# ═══════════════════════════════ end of core ══════════════════════════════════

NAME=libftprintf.a
VG_LEAKS=all            # no static state in ft_printf: any memory left is a leak
clean_project() { make fclean > /dev/null 2>&1; }

# ---- make: identical in libft-fairy, printf-fairy and codexion-fairy ---------
# rule <regex>: the Makefile has a rule for a target that matches
rule() { grep -qE "^([^#:=]+[[:space:]])?($1)([[:space:]][^#:=]*)?[[:space:]]*:([^=]|$)" Makefile; }

# makefile_issues: what the subjects ask of the Makefile, read in it and in
# what make really runs (CMDS, from make -nB, variables expanded), added to
# issues; sets COMPILES, the compile commands
makefile_issues() {
    local r flag
    rule '\$[({]NAME[)}]|'"${NAME//./\\.}" || issues+=("no \$(NAME) rule")
    for r in all clean fclean re; do rule "$r" || issues+=("no '$r' rule"); done
    # $(wildcard) and $(shell) count only when they list .c files: a progress
    # bar may well use them
    grep -vE '^\s*#' Makefile | grep -qE '\$\((wildcard|shell)\b.*\.c\b|^[^#[:space:]][^#]*=[^#]*\*\.c' \
        && issues+=("sources listed with a wildcard: name each file")
    # a compile: -c, or cc (gcc, clang) given the .c files, all in one go
    COMPILES=$(grep -E '(^|\s)-c(\s|$)|(^|[;&|/[:space:]])(cc|gcc|clang)\s.*\.c(\s|$)' <<< "$CMDS")
    if [[ -z $COMPILES ]]; then
        issues+=("make -n shows no compilation")
    else
        grep -vqE '(^|[;&|/[:space:]])cc\s' <<< "$COMPILES" && issues+=("sources not compiled with cc")
        for flag in -Wall -Wextra -Werror; do
            grep -vq -- "$flag" <<< "$COMPILES" && issues+=("sources compiled without $flag")
        done
    fi
    grep -qE '(^|[;&|/[:space:]])libtool\s' <<< "$CMDS" && issues+=("libtool is forbidden")
    [[ $NAME != *.a ]] || grep -qE '(^|[;&|/[:space:]])ar\s' <<< "$CMDS" || issues+=("$NAME not created with ar")
}

# build <label> [goal]: a build from scratch (in parallel; sequential if that
# fails, as some valid Makefiles do not support -j), then the same goal
# again, which must not relink
build() {
    local stamp
    step 📦 "$1"
    make fclean > /dev/null 2>&1
    if ! { make -j"$JOBS" ${2:-} > /dev/null 2>&1 && [[ -f $NAME ]]; } \
        && ! { make fclean > /dev/null 2>&1; make ${2:-} > "$TMP/make.log" 2>&1 && [[ -f $NAME ]]; }; then
        fail; tail -n 15 "$TMP/make.log" | quote
        [[ -f $NAME ]] || say "'make${2:+ $2}' did not create $NAME at the root"
        exit 1
    fi
    stamp=$(stat -c %y "$NAME")
    make ${2:-} > /dev/null 2>&1
    if [[ $(stat -c %y "$NAME") == "$stamp" ]]; then ok; else fail; say "relinks: a second 'make${2:+ $2}' rebuilds $NAME"; fi
}

# leftovers: the objects and libraries a build leaves in the project, one per
# line; few: the first four, and how many there are
leftovers() {
    find . \( -path ./.git -o -path "./$TESTER" \) -prune -o -type f \( -name '*.o' -o -name '*.a' \) -print \
        | sed 's|^\./||' | sort
}
few() { awk 'NR <= 4 {printf "%s%s", sep, $0; sep = " "} END {if (NR > 4) printf " ... (%d in all)", NR}'; }

# rules_job: build, make clean, make re, make fclean, in a copy of the project,
# so that it runs beside the other steps. make re rebuilds everything, which
# fclean then has to remove. Between them, the headers are touched: do objects
# depend on them? One line per problem: "fail: ...", "warn: ..." or "note: ...".
rules_job() {
    local dir=$TMP/rules left before
    mkdir "$dir" && tar --exclude=.git --exclude="$TESTER" -cf - . | tar -xf - -C "$dir" && cd "$dir" || return 1
    make fclean > /dev/null 2>&1
    make -j"$JOBS" > /dev/null 2>&1 || make > /dev/null 2>&1
    make clean > /dev/null 2>&1 || echo "fail: make clean fails"
    left=$(leftovers | grep '\.o$' | few)
    [[ -z $left ]] || echo "fail: make clean leaves objects: $left"
    [[ -f $NAME ]] || echo "warn: make clean removes $NAME: only the objects should go"
    before=$(stat -c %y "$NAME" 2> /dev/null)
    if ! make re > /dev/null 2>&1; then echo "fail: make re fails"
    elif [[ ! -f $NAME || $(stat -c %y "$NAME") == "$before" ]]; then echo "fail: make re does not rebuild $NAME"
    elif [[ -n $(find . -name '*.h' -print -exec touch {} +) ]]; then
        before=$(stat -c %y "$NAME")
        make -j"$JOBS" > /dev/null 2>&1 || make > /dev/null 2>&1
        [[ $(stat -c %y "$NAME" 2> /dev/null) != "$before" ]] \
            || echo "note: a header changed, make rebuilds nothing: no object depends on it (not in the subject)"
    fi
    make fclean > /dev/null 2>&1 || echo "fail: make fclean fails"
    left=$(leftovers | few)
    [[ -z $left ]] || echo "fail: make fclean leaves: $left"
}

# check_clean_rules [label]: the verdict of rules_job, started with `job rules rules_job`
check_clean_rules() {
    local issues=() notes=() infos=() line
    step 🧼 "${1:-Clean rules}"
    await rules
    [[ $(rc rules) -eq 0 ]] || notes+=("could not copy the project to try the rules")
    while IFS= read -r line; do
        case $line in
            fail:*) issues+=("${line#fail: }") ;;
            warn:*) notes+=("${line#warn: }") ;;
            note:*) infos+=("${line#note: }") ;;    # said, without a warning: most projects have it
        esac
    done < "$TMP/rules.log"
    if [[ ${#issues[@]} -gt 0 ]]; then verdict "${issues[@]}"
    elif [[ ${#notes[@]} -gt 0 ]]; then warn
    else ok; fi
    for line in "${notes[@]}" "${infos[@]}"; do say "$line"; done
}
# ---- end of make -------------------------------------------------------------

banner PRINTF-FAIRY
require cc make ar nm tar timeout
norm_start
asan_start
# Signed overflows too, when cc can: undefined, but the result is often right,
# so the test on them only warns
UBSAN=-fsanitize=signed-integer-overflow
job ubsan cc $ASAN_FLAGS $UBSAN "$TMP/probe.c" -o "$TMP/ubsan_probe"
valgrind_start

step 🔖 Version
BONUS=0
grep -Eqs '^bonus[[:space:]]*:' Makefile && BONUS=1
if [[ $BONUS -eq 1 ]]; then note Bonus; else note Mandatory; fi

# Project files: the Makefile, the README, every header and every source the
# Makefile compiles (a local main.c is not one)
step 📂 Files
HEADER=$(sources | grep -E '(^|/)ft_printf\.h$' | head -n 1)
CMDS=$( { make -nB; [[ $BONUS -eq 1 ]] && make -nB bonus; } 2> /dev/null)
COMPILED=$(grep -oE '[^[:space:]/]+\.c\b' <<< "$CMDS" | sort -u | sed 's|.*|&\n*/&|')
issues=()
[[ -f Makefile ]] || issues+=("no Makefile at the root of the repository")
[[ -n $HEADER ]] || issues+=("no ft_printf.h, the header the subject asks for")
if [[ ${#issues[@]} -gt 0 ]]; then verdict "${issues[@]}"
elif ! report_untracked Makefile README.md '*.h' $COMPILED; then ok; fi

check_readme
check_norm

# Compiled against the subject's prototype: a missing declaration is an
# undeclared identifier, a different one a conflicting type.
step 📋 Prototype
INCLUDES=$(sources | grep '\.h$' | xargs -rn1 dirname | sort -u | sed 's/^/-I/')
if [[ -z $HEADER ]]; then
    fail; say "no ft_printf.h"
elif printf '#include "%s"\nint (*fairy)(const char *, ...) = &ft_printf;\nint ft_printf(const char *, ...);\n' \
        "$(basename "$HEADER")" | cc -fsyntax-only $INCLUDES -x c - 2> "$TMP/proto.err"; then
    ok
else
    fail; say "$HEADER must declare: int ft_printf(const char *, ...);"
    grep -m 3 'error' "$TMP/proto.err" | quote
fi

step 🔧 Makefile
[[ -f Makefile ]] || { fail; say "no Makefile"; exit 1; }
job rules rules_job
issues=()
makefile_issues
# A libft/ folder holds the sources and the Makefile of the libft, which the
# Makefile of the project must call (a folder it never mentions is not used)
if [[ -n $(find libft -name '*.c' -print -quit 2> /dev/null) ]]; then
    if [[ ! -f libft/Makefile ]]; then
        issues+=("libft/ has no Makefile: the subject asks for its associated Makefile")
    elif grep -vE '^\s*#' Makefile | grep -qiE 'libft([^p]|$)' \
        && ! grep -qE 'Entering directory .*/libft|(-C|cd)[[:space:]]+\.?/?libft' <<< "$CMDS"; then
        issues+=("libft/ is not built through its own Makefile: call it with make -C libft")
    fi
fi
verdict "${issues[@]}"

# Reads the archive itself, so objects built in a subfolder (libft) count too.
# Allowed: malloc, free, write; va_* are builtins.
externals() {
    local sym found=()
    step 🔍 "$1"
    for sym in $(comm -23 <(nm -u "$NAME" 2> /dev/null | awk '$1 == "U" {print $2}' | sort -u) \
            <(nm --defined-only "$NAME" 2> /dev/null | awk 'NF == 3 {print $3}' | sort -u)); do
        [[ $sym =~ ^(malloc|free|write)$ ]] || emitted "$sym" || found+=("$sym, called in $(nm -A -u "$NAME" \
            | awk -v s="$sym" '$NF == s {split($1, p, ":"); print p[2]}' | sort -u | xargs)")
    done
    [[ ${#found[@]} -gt 0 ]] && found=("${found[@]/#/forbidden: }")
    verdict "${found[@]}"
}

# debug_copy <name>: a copy of the project in $TMP/<name>, without the objects
# and libraries it may hold: made before the build, which removes them
debug_copy() {
    mkdir "$TMP/$1" && tar --exclude=.git --exclude="$TESTER" --exclude='*.o' --exclude='*.a' -cf - . \
        | tar -xf - -C "$TMP/$1"
}

# debug_lib <name> <cc> [goal]: the library built in that copy with CC="<cc>",
# which reaches every $(CC), those of a libft sub-make too; a Makefile that
# ignores it builds the library as it is
debug_lib() {
    make -C "$TMP/$1" -j"$JOBS" CC="$2" ${3:-} > /dev/null 2>&1 \
        || make -C "$TMP/$1" CC="$2" ${3:-} > /dev/null 2>&1
    [[ -f $TMP/$1/$NAME ]]
}

# debug_libs [goal] [suffix]: the libraries the tests link with, built in
# copies, in the background: with -g for Valgrind, whose reports then point to
# the lines of the sources, and with ASan for the other tests
debug_libs() {
    local d
    await ubsan
    [[ $(rc ubsan) -eq 0 ]] || UBSAN=""
    for d in debug sanitized; do debug_copy "$d${2:-}"; done
    job "debug${2:-}" debug_lib "debug${2:-}" "cc -g" ${1:-}
    job "sanitized${2:-}" debug_lib "sanitized${2:-}" "cc -g $ASAN_FLAGS $UBSAN" ${1:-}
}

# build_tests <label> <tag> <suffix> <tests...>: links each test file with the
# library of debug_libs (the project's own if that build failed): the leak
# tests with the -g one, the others with the ASan one, when ASan works
build_tests() {
    local label=$1 tag=$2 sfx=$3 t lib flags errors=""
    shift 3
    asan_ready
    valgrind_ready
    step 🔨 "$label"
    for t in "$@"; do
        lib=debug$sfx flags=""
        [[ $t == basic_* && -n $ASAN ]] && lib=sanitized$sfx flags="$ASAN $UBSAN"
        await "$lib"
        if [[ $(rc "$lib") -eq 0 ]]; then lib=$TMP/$lib; else lib=.; fi
        job "cc_$tag$t" cc -g $flags -Wall -Wextra -Wno-format "$TESTER/$t.c" "$TESTER/utils.c" \
            -o "$TMP/$tag$t" -no-pie -L"$lib" -lftprintf -Wl,--wrap=malloc
    done
    for t in "$@"; do
        await "cc_$tag$t"
        [[ $(rc "cc_$tag$t") -eq 0 ]] || errors+="$t.c:"$'\n'"$(head -n 12 "$TMP/cc_$tag$t.log")"$'\n'
    done
    if [[ -z $errors ]]; then ok; else fail; printf '%s' "$errors" | quote; exit 1; fi
}

debug_libs
[[ $BONUS -eq 1 ]] && debug_libs bonus _bonus

# The runs of a part start as soon as it is built, in the background: the
# mandatory tests run while the bonus builds.
build Build
check_clean_rules
externals "External functions"
build_tests "Test build" m_ "" basic_tests leak_tests
queue main m_basic tests "basic_tests" "$TMP/m_basic_tests"
queue main m_leak memcheck "leak_tests" "$TMP/m_leak_tests"

if [[ $BONUS -eq 1 ]]; then
    # The mandatory tests run again: a bonus often rewrites every conversion
    build "Bonus build" bonus
    externals "Bonus external functions"
    build_tests "Bonus test build" b_ _bonus basic_tests basic_tests_bonus leak_tests leak_tests_bonus
    queue bonus b_basic tests "basic_tests (bonus build)" "$TMP/b_basic_tests"
    queue bonus b_basic_bonus tests "basic_tests_bonus" "$TMP/b_basic_tests_bonus"
    queue bonus b_leak memcheck "leak_tests (bonus build)" "$TMP/b_leak_tests"
    queue bonus b_leak_bonus memcheck "leak_tests_bonus" "$TMP/b_leak_tests_bonus"
fi

step 🧪 Tests
run_queue main
if [[ $BONUS -eq 1 ]]; then
    step 🧪 "Bonus tests"
    run_queue bonus
fi
exit $FAILED
