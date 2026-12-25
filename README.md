<p align="center">
  <img src="assets/banner.svg" alt="printf-fairy: a byte-exact tester for 42's ft_printf" width="100%">
</p>

<p align="center">
  <a href="https://github.com/sys-harmony/printf-fairy/actions/workflows/selftest.yml"><img alt="selftest" src="https://img.shields.io/github/actions/workflow/status/sys-harmony/printf-fairy/selftest.yml?branch=main&style=flat-square&label=selftest&labelColor=0d1117"></a>
  <img alt="42 subject v12.1" src="https://img.shields.io/badge/42_subject-v12.1-a21caf?style=flat-square&labelColor=0d1117">
  <img alt="Linux" src="https://img.shields.io/badge/platform-Linux-a21caf?style=flat-square&labelColor=0d1117&logo=linux&logoColor=white">
  <img alt="Bash 4.4+" src="https://img.shields.io/badge/Bash-4.4%2B-a21caf?style=flat-square&labelColor=0d1117&logo=gnubash&logoColor=white">
  <img alt="C" src="https://img.shields.io/badge/engine-C-a21caf?style=flat-square&labelColor=0d1117&logo=c&logoColor=white">
  <img alt="AddressSanitizer and Valgrind" src="https://img.shields.io/badge/memcheck-ASan_%2B_Valgrind-a21caf?style=flat-square&labelColor=0d1117">
  <img alt="runtime ~2 s" src="https://img.shields.io/badge/runtime-~2_s-a21caf?style=flat-square&labelColor=0d1117">
  <img alt="license MIT" src="https://img.shields.io/badge/license-MIT-a21caf?style=flat-square&labelColor=0d1117">
</p>

<p align="center"><sub>Parallel fork-per-test runner in C and Bash · fault injection through <code>--wrap</code> · one engine shared by four testers</sub></p>

A tester for 42's **ft_printf** (subject v12.1). About 22,000 formats compared byte for byte with the real `printf`, return values included, under AddressSanitizer, leaks under Valgrind, plus every check the subject asks for, in about 2 seconds.

One of four testers, with [libft-fairy](https://github.com/sys-harmony/libft-fairy), [gnl-fairy](https://github.com/sys-harmony/gnl-fairy) and [codexion-fairy](https://github.com/sys-harmony/codexion-fairy): same display, same verdicts, same engine.

**Under the hood:** a Bash driver checks the subject's rules while the test binaries build in parallel, then runs them on every core. Each test forks into its own process with a timeout, `-Wl,--wrap` makes `malloc` fail on demand, and AddressSanitizer and Valgrind reports come down to the faulty line of your code. One engine for the four testers, itself tested on every push against a reference project and known bugs.

## 🚀 Usage

Clone it inside your ft_printf repository, then run it:

```bash
git clone https://github.com/sys-harmony/printf-fairy.git
./printf-fairy/run.sh          # failing tests only
./printf-fairy/run.sh -v       # every test
./printf-fairy/run.sh -x       # up to the first failure only
./printf-fairy/run.sh --log    # failing tests here, every test in printf-fairy/trace.log
```

The exit status is `0` when everything passed (warnings included), `1` otherwise, and `2` when the tester cannot run (a missing tool, an unknown option), so it fits in a script or a CI. Colors show on a terminal only, and never with `NO_COLOR` set: redirected to a file, the output is plain text.

`--log` writes a trace to `printf-fairy/trace.log`, or elsewhere with `--log=FILE`: what `-v` shows, without colors, under the date, the commits of the tester and of your project, the system, and the versions of `cc`, `valgrind` and `norminette`. One file to keep from a CI run or to show in an evaluation.

`-x` (or `--fail-fast`) stops at the first failure: the test that failed is shown, then the verdict; the steps after it do not run. A run takes seconds instead of minutes while you fix one thing at a time, but only a run without it gives the whole picture.

## 📊 Output

```
╔════════════════════════════════════════════╗
║              PRINTF-FAIRY 🧚               ║
╚════════════════════════════════════════════╝

🔖 Version ............................. Bonus
📂 Files ................................ Done
📖 README ............................... Done
📝 Norm ................................. Done
📋 Prototype ............................ Done
🔧 Makefile ............................. Done
📦 Build ................................ Done
🧼 Clean rules .......................... Done
🔍 External functions ................... Done
🔨 Test build ........................... Done
📦 Bonus build .......................... Done
🔍 Bonus external functions ............. Done
🔨 Bonus test build ..................... Done
🧪 Tests .............................. Failed

── ft_printf conversions ─────────────────────
[KO] %c, every byte from 0 to 255
     ↳ format   "[%c]"
       expected "[\x00]"  ret 3
       got      "[]"  ret 2
[KO] %p: NULL, top bit set, stack, heap
     ↳ format   "[%p]"
       expected "[0xffffffffffffffff]"  ret 20
       got      "[0x-1]"  ret 6

🧪 Bonus tests ......................... Done
🧹 Cleanup .............................. Done

╔════════════════════════════════════════════╗
║            OH NO... YOU FAILED!            ║
╚════════════════════════════════════════════╝

✘ Tests · 2/55 tests failed · 1.84s
```

Only what did not pass is listed, each time with its reason: the format, the bytes expected and the bytes written (non-printable ones as `\xHH`, long outputs cut around the first difference), a crash signal or a timeout. Tests are built with `-g`: what follows points to your file and line.

A failure whose reason repeats an earlier one is not shown again: the first one says in how many more tests it happened and names up to three of them. `-v` and the trace still show every test.

- An AddressSanitizer report comes in three lines: the error, the line of your code where it happens and its caller, and the memory involved: where the block was allocated or freed, or the variable overrun. A test that hits the same error as the one above says so in one line: one bug often fails many tests.
- Valgrind's findings come summed up, once per issue however many runs and tests hit it: what it is (a leak, an invalid read...), the line of your code where it starts, its callers there, and the runs and tests that showed it. At most five issues show, all of them with `-v`.
- The full reports are kept in `printf-fairy/sanitizer.log` and `printf-fairy/valgrind.log`, never printed: `-v` adds the tests that passed, not thousands of lines.

## ⚖️ Failures and warnings

A **failure** is a bug or a clear subject violation. A **warning** is something debatable: worth a look, maybe a question from your evaluator, never a failure; a test that only warns shows `[WARN]`, not `[KO]`. A working ft_printf passes. Under the green or red verdict, a yellow line says so when there are warnings above, a failed run included.

Warnings, for ft_printf:

- a combination the C standard leaves undefined (flag `0` on `%s`, `+` on `%u`, a precision on `%p`, `%5%`...) that differs from glibc
- a return value other than `-1` when stdout is closed (write errors are not in the subject)
- what evaluators often try although it is undefined: `ft_printf(NULL)` not returning `-1` or crashing, a format ending in `%` read past its end, an unknown conversion (`%k`) crashing
- bugs that the output does not show: a signed overflow on `INT_MIN`, `%.3s` reading past the 3 characters it prints
- a README that does not look like the subject's description
- project files that git does not track, hence not graded, or deleted but still committed, hence graded
- outside git, a `.c` with an active `main()` that the build does not use (a local test): left out of the checks, and named; a `main()` in a comment does not count, one left in a built source stays graded
- `norminette` or `valgrind` missing, `valgrind` or AddressSanitizer not working: that check did not run, and the tester says how to install or fix it

## 🧪 What is checked

| Step | What |
|---|---|
| 🔖 Version | Bonus when the Makefile has a `bonus` rule |
| 📂 Files | a Makefile and `ft_printf.h`; project files not committed, or deleted but still committed; outside git, a `.c` with an active `main()` that the Makefile does not name is left out (warning) |
| 📖 README | there at the root of the repository (failure), with the italic first line, *Description*, *Instructions*, *Resources* and how AI was used (warnings). Any language goes: a translation is checked for its italics, its "42", its headings and its mention of AI; what a pattern cannot read surely is left to the evaluator |
| 📝 Norm | `norminette` on every graded `.c` and `.h`, `libft/` included |
| 📋 Prototype | the compiler checks `ft_printf.h` against `int ft_printf(const char *, ...)` |
| 🔧 Makefile | `$(NAME)`, `all`, `clean`, `fclean`, `re`; `cc -Wall -Wextra -Werror` on every compilation `make -n` shows, sub-makes included; `ar`, no `libtool`; no wildcard; a `libft/` folder has its own Makefile, which the project's one calls (`make -C libft`) |
| 📦 Build | a build from scratch, then `make` again must not relink; same for `make bonus` |
| 🧼 Clean rules | in a copy of the project: `make clean` removes every object (a warning if it removes `libftprintf.a` too), `make re` rebuilds the library, `make fclean` leaves no object and no library, `libft/` included; when a changed header rebuilds nothing, a line says so, without a warning: the subject does not ask for it |
| 🔍 External functions | in `libftprintf.a` itself: `malloc`, `free`, `write` only. `memset`, `memcpy` and `__stack_chk_fail` the compiler emits on its own are allowed, unless written in the sources |
| 🧪 Tests | below, against the mandatory build, then everything again against the bonus build |

**Mandatory conversions:** `%c` for every byte from 0 to 255; `%s` with empty, whitespace, high bytes, a format inside, `NULL`, 3000 characters; `%p` with `NULL`, the top bit set, stack and heap addresses; `%d %i %u %x %X` swept over 0, ±1, powers of 10 and 16, `INT_MIN`, `UINT_MAX`, negative arguments; `%%`. Then formats: empty, text only, 5000 characters, every conversion at once, 20 in a row.

**Robustness:** each `malloc` failing in turn (no crash allowed), stdout closed (warning).

**Outside the subject (warnings):** `ft_printf(NULL)`, `"abc%"` and `"[%k]"`. These formats sit at the very end of a page whose next page is unreadable, so reading past their `'\0'` crashes instead of going unnoticed. Then `INT_MIN`, `INT_MAX` and `UINT_MAX` with the compiler's signed overflow check and, in the bonus, `%.3s` of an array of 3 characters without a `'\0'`, which the C standard allows.

**Bonus:** one test per classic pitfall (`0` ignored with `-` or a precision, `#` with 0, `+` beats space, `.0` on 0, `%10s` on `NULL`...), the undefined combinations (warnings), then **exhaustive sweeps**: every combination of 15 flag sets × 5 widths × 7 precisions × values, for each conversion. `defined()` sorts them: what the standard defines must match glibc, the rest only warns.

**Leaks:** Valgrind on short, 8 KB, `NULL` and many-argument prints, huge widths and precisions; any leak, invalid access or uninitialised value fails.

## 🔍 How it works

- `CHECK(fmt, ...)` runs `ft_printf`, then `printf`, with the same arguments, captures what each writes to stdout in a temp file and compares the raw bytes, so a `'\0'` cannot end the comparison early, and the return values.
- Every test runs in its own process with a timeout: a crash or an infinite loop fails that test only, and the remaining timeouts shrink to 1 second.
- The mandatory tests run in the background while the bonus builds; norminette starts at once. Every core of the machine is used. The clean rules are tried in a copy of the project, beside the other steps.
- `-Wl,--wrap=malloc` routes the library's `malloc` through the tester, which can make the n-th one fail.
- The library is built again in two copies of the project, `libft/` sub-make included: with `make CC="cc -g -fsanitize=address"` (and the signed overflow check, where `cc` has it) for the functional tests, with `CC="cc -g"` for the leak tests under Valgrind. ASan, compiled in, is fast enough for every test and catches overflows even without a crash, on the stack too; Valgrind, 20 to 50 times slower, catches leaks and uninitialised values. A Makefile that ignores `CC` gets neither.
- The test binaries print every test and tag the lines only `-v` shows: one run gives the terminal its view, and the trace of `--log` the full one.

## ✅ Self-test

The tester is tested too. It must pass a reference project without a warning, and catch known bugs, one patch each, with the lines it must report. All are solutions to the subject, so they stay in a private repository. `selftest/selftest.sh` runs the tester on all of them, as cloned in a project; GitHub Actions does it on every push and pull request, on Ubuntu 22.04 with `mawk` as on 42's machines and on the latest Ubuntu with `gawk`, and keeps the traces.

## 📋 Requirements

Linux with `bash` 4.4+, `cc` (AddressSanitizer used when available), `make`, `nm`, `valgrind`, `norminette` (`pipx install norminette`), `perl` and coreutils. A missing tool stops the run with the package that provides it; `valgrind` and `norminette` only skip their check. The reference is glibc's `printf` (`(nil)` for a `NULL` `%p`), as on 42's machines.

## 📁 Structure

```
printf-fairy/
├── .github/workflows/   # the self-test, on every push
├── assets/banner.svg    # this page's banner
├── LICENSE              # MIT
├── run.sh               # the steps; its "fairy core" is shared by the four testers
├── utils.c              # capture, comparison, malloc wrapper; the C fairy core
├── printf_fairy.h       # CHECK, CHECK_UB and SWEEP
├── basic_tests.c        # mandatory conversions
├── basic_tests_bonus.c  # flags, undefined combinations, sweeps
├── leak_tests.c         # under Valgrind
├── leak_tests_bonus.c   # under Valgrind, bonus paths
└── selftest/            # runs the tester on a reference project and known bugs (private)
```

Adding a test: write a function of `CHECK()` calls and add it to its group's table.

## 💖 Credits

Created with ✨ by **sys-harmony**. Issues and new edge cases are welcome. Released under the [MIT License](LICENSE).
