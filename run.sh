#!/bin/bash
# printf-fairy: a tester for 42's ft_printf (subject v12.1).
# Clone it inside your ft_printf repository, then: ./run.sh [-v|--verbose]

# ═════════════════════════════════ fairy core ═════════════════════════════════
# Identical in libft-fairy, printf-fairy and gnl-fairy: display, steps, the
# checks the three subjects share, and the parallel test runner.

set -u

# Colors on a terminal only, and never with NO_COLOR set (no-color.org)
if [[ -t 1 && -z ${NO_COLOR:-} ]]; then
    RED=$'\033[31m' GREEN=$'\033[32m' YELLOW=$'\033[33m' PINK=$'\033[95m'
    BOLD=$'\033[1m' DIM=$'\033[2m' RESET=$'\033[0m'
else
    RED="" GREEN="" YELLOW="" PINK="" BOLD="" DIM="" RESET=""
fi
WIDTH=46                       # banner width; every status word ends there
JOBS=$(nproc 2> /dev/null || echo 4)
VERBOSE=0

for arg in "$@"; do
    case $arg in
        -v|--verbose) VERBOSE=1 ;;
        -h|--help)    echo "usage: $0 [-v|--verbose]"; exit 0 ;;
        *)            echo "usage: $0 [-v|--verbose]" >&2; exit 2 ;;
    esac
done

TESTER_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
TESTER=$(basename "$TESTER_DIR")
cd "$TESTER_DIR/.." || exit 1
TMP=$(mktemp -d "/tmp/$TESTER.XXXXXX") || exit 1
export FAIRY_STATS=$TMP/stats   # each test binary appends "passed failed warned", a Valgrind run "... vg"
export FAIRY_TESTER_DIR=$TESTER_DIR  # the test binaries tell the project's code from the tester's
VG_LOG=$TESTER_DIR/valgrind.log # the full reports of the Valgrind runs that found something
export FAIRY_SANITIZER_LOG=$TESTER/sanitizer.log    # the full sanitizer reports (relative: shown as is)
rm -f "$VG_LOG" "$FAIRY_SANITIZER_LOG"
FAILED=0 WARNED=0 FAILED_STEPS="" START=$(date +%s%N)
SEP=0                           # 1 once details were printed: a blank line before the next step
declare -A PIDS

# ---- display -----------------------------------------------------------------
# box <color> <text> [emoji]: a WIDTH-wide double-line box, text centered
box() {
    local text=$2 w=${#2} bar l
    [[ -n ${3:-} ]] && text+=" $3" w=$((w + 3))
    printf -v bar '%*s' $((WIDTH - 2)) ''
    l=$(( (WIDTH - 2 - w) / 2 ))
    printf '%s╔%s╗\n║%*s%s%*s║\n╚%s╝%s\n' "$1" "${bar// /═}" $l '' "$text" \
        $((WIDTH - 2 - w - l)) '' "${bar// /═}" "$RESET"
}

# step <emoji> <label> opens a step line, after a blank one if the previous step
# printed details (SEP); ok, fail, warn or note closes it with a dot leader and
# a status word ending in column WIDTH. Details go below.
step() { [[ $SEP -eq 1 ]] && { echo; SEP=0; }; STEP=$2 STEP_COL=$((${#2} + 4)); printf '%s %s ' "$1" "$2"; }
status() {
    local dots
    printf -v dots '%*s' $((WIDTH - STEP_COL - ${#2} - 1)) ''
    printf '%s%s%s %s%s%s\n' "$DIM" "${dots// /.}" "$RESET" "$1" "$2" "$RESET"
}
ok()   { status "$GREEN" Done; }
fail() { FAILED=1 SEP=1 FAILED_STEPS+="${FAILED_STEPS:+, }$STEP"; status "$RED" Failed; }
warn() { WARNED=1 SEP=1; status "$YELLOW" Warning; }
note() { status "$BOLD" "$1"; }
# verdict <issues...>: fails with one line per issue, or succeeds
verdict() { if [[ $# -eq 0 ]]; then ok; else fail; for i in "$@"; do say "$i"; done; fi; }

say()   { printf '   ↳ %s\n' "$*"; }          # one detail line under a step
quote() { plain | sed 's/^/     /'; }          # indents what it reads
# plain: what it reads, without color codes when colors are off: the test
# binaries and norminette always print them
plain() { if [[ -n $RESET ]]; then cat; else sed 's/\x1b\[[0-9;]*m//g'; fi; }

# section <title>: the header of a block of results, as test binaries print it
section() {
    local line n=$((WIDTH - ${#1} - 4))
    printf -v line '%*s' $((n > 3 ? n : 3)) ''
    printf '\n%s──%s %s%s%s %s%s%s\n' "$DIM" "$RESET" "$BOLD" "$1" "$RESET" "$DIM" "${line// /─}" "$RESET"
}

# ---- end of run: cleanup and verdict -----------------------------------------
clean_project() { :; }
kill_tree() { local c; for c in $(pgrep -P "$1" 2> /dev/null); do kill_tree "$c"; done; kill "$1" 2> /dev/null; }

finish() {
    local rc=$? pid total=0 ko=0 runs=0 bad=0 warned=0 secs counts
    for pid in $(pgrep -P $$ 2> /dev/null); do kill_tree "$pid"; done
    if [[ $rc -eq 130 ]]; then
        clean_project; rm -rf "$TMP"
        printf '\n%sInterrupted: no verdict.%s\n\n' "$YELLOW" "$RESET"
        return
    fi
    step 🧹 Cleanup; clean_project; ok
    [[ -f $FAIRY_STATS ]] && read -r total ko runs bad warned < <(awk '{w += $3} $4 == "vg" {vp += $1; vf += $2; next}
        {p += $1; f += $2} END {print p + f, f + 0, vp + vf, vf + 0, w + 0}' "$FAIRY_STATS")
    rm -rf "$TMP"
    secs=$(( ($(date +%s%N) - START) / 10000000 ))
    printf -v secs '%d.%02ds' $((secs / 100)) $((secs % 100))
    echo
    if [[ $FAILED -eq 0 ]]; then
        counts="$total tests"
        [[ $runs -gt 0 ]] && counts+=" and $runs Valgrind run$( ((runs > 1)) && echo s)"
        box "$GREEN" "OH MY, YOU PASSED!"
        printf '\n%s✔ %s passed in %s%s\n' "$GREEN" "$counts" "$secs" "$RESET"
    else
        [[ $ko -gt 0 ]] && counts="$ko/$total tests"
        [[ $bad -gt 0 ]] && counts+="${counts:+ and }$bad/$runs Valgrind run$( ((runs > 1)) && echo s)"
        box "$RED" "OH NO... YOU FAILED!"
        printf '\n%s✘ %s%s · %s%s\n' "$RED" "$FAILED_STEPS" "${counts:+ · $counts failed}" "$secs" "$RESET"
    fi
    # Under the green or red line, a step that warned or a test run that reported
    # a warning (a failed run lists them too: the tests count them apart)
    [[ $WARNED -eq 1 || $warned -gt 0 ]] && printf '%s⚠ warnings above: not failures, worth a look%s\n' "$YELLOW" "$RESET"
    echo
}
trap finish EXIT
trap 'exit 130' INT TERM

# ---- background jobs ---------------------------------------------------------
# job <name> <cmd...>: runs cmd in the background, at most JOBS at once. Its
# output lands in $TMP/<name>.log, its exit status in $TMP/<name>.rc; cmd
# finds its name in JOB.
job() {
    local name=$1
    shift
    while [[ $(jobs -rp | wc -l) -ge $JOBS ]]; do wait -n; done
    { JOB=$name; "$@" > "$TMP/$name.log" 2>&1; echo $? > "$TMP/$name.rc"; } &
    PIDS[$name]=$!
}
await() { local n; for n in "$@"; do wait "${PIDS[$n]}" 2> /dev/null; done; }
rc() { cat "$TMP/$1.rc" 2> /dev/null || echo 1; }

# ---- checks shared by the three subjects -------------------------------------
in_git() { git rev-parse --is-inside-work-tree > /dev/null 2>&1; }

# local_test <file>: a .c with an active main() (comments do not count: a test
# main left in a comment is common) that the project does not build, hence a
# local test. The Makefile next to the file names what is built; $KEEP names the
# files of a project without Makefile. A main() left active in a library source
# is a defect, not a test: the file stays graded.
local_test() {
    local base=${1##*/} dir=${1%/*}
    [[ $dir == "$1" ]] && dir=.
    [[ " ${KEEP:-} " == *" $1 "* ]] && return 1
    grep -qswF -e "$base" -e "${base%.c}" Makefile "$dir/Makefile" && return 1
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

# check_readme: README.md as the subjects describe it. A missing one fails;
# its shape only warns, and only on what a pattern can tell for sure, so a
# README in any language passes: a first line that is not the English
# sentence may be its translation, of which only the italics and the "42"
# are checked, and sections not named in English are counted.
check_readme() {
    local issues=() readme=README.md top first text italic=0 n missing=() s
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
    # the first line with text, without a quote mark, a line break or HTML
    # wrappers: none of them changes how it shows
    first=$(sed $'1s/^\xEF\xBB\xBF//; s/\r$//' "$readme" | grep -m 1 '[^[:space:]]' \
        | sed -E 's/^[[:space:]]*(>[[:space:]]*)?//; s#[[:space:]]*(<br */?>|\\)?[[:space:]]*$##I
            :a; s#^<(p|div|span|sub|sup|center)( [^>]*)?>[[:space:]]*##I; s#[[:space:]]*</(p|div|span|sub|sup|center)>$##I; ta')
    # *x*, ***x***, **_x_**, _x_, ___x___, <i>x</i> or <em>x</em>, but not **bold**
    grep -qiE '^(\*[^*](.*[^*])?\*|\*\*\*.+\*\*\*|\*\*_.+_\*\*|_[^_](.*[^_])?_|___.+___|__\*.+\*__|<(i|em)>.*</(i|em)>)\.?$' <<< "$first" && italic=1
    text=$(sed -E 's#^(\*+|_+|<(i|em)>)+##I; s#(\*+|_+|</(i|em)>)+\.?$##I; s/[[:space:]]+/ /g' <<< "$first")
    if grep -qi '^This project' <<< "$text"; then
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
    if [[ ${#missing[@]} -gt 0 ]]; then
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
    if ! command -v valgrind > /dev/null; then
        echo "0 0 1 vg" >> "$FAIRY_STATS"
        section "valgrind · $1"; say "valgrind not found: leaks NOT checked"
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
    echo "$1" > "$TMP/$JOB.vgt"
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
# code; the full reports go to valgrind.log. -v shows every issue, and the
# clean runs in one line. Returns 1 when it printed nothing.
vg_summary() {
    local name total=0 files=() clean="" out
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
    [[ ${#files[@]} -eq 0 && ( $VERBOSE -eq 0 || $total -eq 0 ) ]] && return 1
    [[ ${#files[@]} -eq 0 ]] && files=(/dev/null)
    out=$(awk -F '\t' -v total="$total" -v logf="$TESTER/valgrind.log" -v clean="$clean" -v verbose="$VERBOSE" \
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
    function runs(list,    i, n, a, k, key, heads, vals) {
        n = split(list, a, SUBSEP)
        for (i = 1; i <= n; i++) {
            if (!match(a[i], / · [^ =]+=[^ ]+$/)) return join(list, 4)
            k = substr(a[i], RSTART + 3); sub(/=.*/, "", k)
            if (key != "" && k != key) return join(list, 4)
            key = k
            heads = add(heads, substr(a[i], 1, RSTART - 1))
            vals = add(vals, substr(a[i], RSTART + length(k) + 4))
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
            printf "%s[KO]%s %s", st[k] == "KO" ? red : yellow, reset, what[k]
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
    }' "${files[@]}" 2> /dev/null)
    if [[ $out != valgrind* ]]; then        # never hide a failure behind a broken summary
        section valgrind; say "issues found, see $TESTER/valgrind.log"; return 0
    fi
    section "${out%%$'\n'*}"
    printf '%s\n' "${out#*$'\n'}"
}

# lenient <cmd...>: runs tests or memcheck where a failure only warns
# (outside the subject, or debatable)
lenient() { LENIENT=1 "$@"; }

# queue <list> <name> <cmd...>: starts a run in the background, in a named
# list. run_queue <list> waits for the list, closes the step with the worst
# status and prints the reports in order.
queue() { local list=$1; shift; eval "Q_$list+=(\"\$1\")"; job "$@"; }
run_queue() {
    local -n runs=Q_$1
    local name worst=0 code
    await "${runs[@]}"
    for name in "${runs[@]}"; do
        code=$(rc "$name")
        if [[ $code -eq 2 ]]; then [[ $worst -eq 0 ]] && worst=2; elif [[ $code -ne 0 ]]; then worst=1; fi
    done
    case $worst in 0) ok ;; 2) warn ;; *) fail ;; esac
    for name in "${runs[@]}"; do
        [[ -s $TMP/$name.log ]] && SEP=1
        plain < "$TMP/$name.log"
    done
    vg_summary "${runs[@]}" && SEP=1
}

# ═══════════════════════════════ end of core ══════════════════════════════════

NAME=libftprintf.a
VG_LEAKS=all            # no static state in ft_printf: any memory left is a leak
clean_project() { make fclean > /dev/null 2>&1; }

# ---- clean rules: identical in libft-fairy and printf-fairy ------------------
# leftovers: the objects and libraries a build leaves in the project, one per
# line; few: the first four, and how many there are
leftovers() {
    find . \( -path ./.git -o -path "./$TESTER" \) -prune -o -type f \( -name '*.o' -o -name '*.a' \) -print \
        | sed 's|^\./||' | sort
}
few() { awk 'NR <= 4 {printf "%s%s", sep, $0; sep = " "} END {if (NR > 4) printf " ... (%d in all)", NR}'; }

# rules_job: build, make clean, make re, make fclean, in a copy of the project,
# so that it runs beside the other steps. make re rebuilds everything, which
# fclean then has to remove. One line per problem: "fail: ..." or "warn: ...".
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
    elif [[ ! -f $NAME || $(stat -c %y "$NAME") == "$before" ]]; then echo "fail: make re does not rebuild $NAME"; fi
    make fclean > /dev/null 2>&1 || echo "fail: make fclean fails"
    left=$(leftovers | few)
    [[ -z $left ]] || echo "fail: make fclean leaves: $left"
}

# check_clean_rules: the verdict of rules_job, started with `job rules rules_job`
check_clean_rules() {
    local issues=() notes=() line
    step 🧼 "Clean rules"
    await rules
    [[ $(rc rules) -eq 0 ]] || notes+=("could not copy the project to try the rules")
    while IFS= read -r line; do
        case $line in
            fail:*) issues+=("${line#fail: }") ;;
            warn:*) notes+=("${line#warn: }") ;;
        esac
    done < "$TMP/rules.log"
    if [[ ${#issues[@]} -gt 0 ]]; then verdict "${issues[@]}"
    elif [[ ${#notes[@]} -gt 0 ]]; then warn
    else ok; fi
    for line in "${notes[@]}"; do say "$line"; done
}

echo; box "$PINK" "PRINTF-FAIRY" 🧚; echo
norm_start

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

# Rules and flags as make really runs them (make -n), variables expanded
step 🔧 Makefile
[[ -f Makefile ]] || { fail; say "no Makefile"; exit 1; }
job rules rules_job
rule() { grep -qE "^([^#:=]+[[:space:]])?($1)([[:space:]][^#:=]*)?[[:space:]]*:([^=]|$)" Makefile; }
issues=()
rule '\$[({]NAME[)}]|libftprintf\.a' || issues+=("no \$(NAME) rule")
for r in all clean fclean re; do rule "$r" || issues+=("no '$r' rule"); done
# $(wildcard) and $(shell) count only when they list .c files: a progress bar
# may well use them
grep -vE '^\s*#' Makefile | grep -qE '\$\((wildcard|shell)\b.*\.c\b|^[^#[:space:]][^#]*=[^#]*\*\.c' \
    && issues+=("sources listed with a wildcard: name each file")
COMPILES=$(grep -E '(^|\s)-c(\s|$)' <<< "$CMDS")
if [[ -z $COMPILES ]]; then
    issues+=("make -n shows no compilation")
else
    grep -vqE '(^|[;&|/[:space:]])cc\s' <<< "$COMPILES" && issues+=("sources not compiled with cc")
    for flag in -Wall -Wextra -Werror; do
        grep -vq -- "$flag" <<< "$COMPILES" && issues+=("sources compiled without $flag")
    done
fi
grep -qE '(^|[;&|/[:space:]])libtool\s' <<< "$CMDS" && issues+=("libtool is forbidden")
grep -qE '(^|[;&|/[:space:]])ar\s' <<< "$CMDS" || issues+=("$NAME not created with ar")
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

# debug_lib <name> [goal]: the library built with -g in that copy, so that
# Valgrind reports point to the lines of its sources. CC="cc -g" reaches every
# $(CC), those of a libft sub-make too; a Makefile that ignores it just stays
# without lines.
debug_lib() {
    make -C "$TMP/$1" -j"$JOBS" CC="cc -g" ${2:-} > /dev/null 2>&1 \
        || make -C "$TMP/$1" CC="cc -g" ${2:-} > /dev/null 2>&1
    [[ -f $TMP/$1/$NAME ]]
}

# build_tests <label> <tag> <debug build> <tests...>: links each test file with
# the library, the one built with -g if that worked, else the project's own
build_tests() {
    local label=$1 tag=$2 dbg=$3 t errors="" lib=.
    shift 3
    step 🔨 "$label"
    await "$dbg"
    [[ $(rc "$dbg") -eq 0 ]] && lib=$TMP/$dbg
    for t in "$@"; do
        job "cc_$tag$t" cc -g -Wall -Wextra -Wno-format -DVERBOSE=$VERBOSE "$TESTER/$t.c" "$TESTER/utils.c" \
            -o "$TMP/$tag$t" -no-pie -L"$lib" -lftprintf -Wl,--wrap=malloc
    done
    for t in "$@"; do
        await "cc_$tag$t"
        [[ $(rc "cc_$tag$t") -eq 0 ]] || errors+="$t.c:"$'\n'"$(head -n 12 "$TMP/cc_$tag$t.log")"$'\n'
    done
    if [[ -z $errors ]]; then ok; else fail; printf '%s' "$errors" | quote; exit 1; fi
}

# The -g libraries are built in copies, in the background, beside the build
debug_copy debug; job debug debug_lib debug
if [[ $BONUS -eq 1 ]]; then debug_copy debug_bonus; job debug_bonus debug_lib debug_bonus bonus; fi

# The runs of a part start as soon as it is built, in the background: the
# mandatory tests run while the bonus builds.
build "Build"
check_clean_rules
externals "External functions"
build_tests "Test build" m_ debug basic_tests leak_tests
queue main m_basic tests "basic_tests" "$TMP/m_basic_tests"
queue main m_leak memcheck "leak_tests" "$TMP/m_leak_tests"

if [[ $BONUS -eq 1 ]]; then
    # The mandatory tests run again: a bonus often rewrites every conversion
    build "Bonus build" bonus
    externals "Bonus external functions"
    build_tests "Bonus test build" b_ debug_bonus basic_tests basic_tests_bonus leak_tests leak_tests_bonus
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
