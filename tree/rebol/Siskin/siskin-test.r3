Rebol [
	title:   "Siskin inner code test file"
	file:    %siskin-test.r3
	Purpose: {
		Tests Siskin's internal functions and the project emitters
		without building anything.

		Usage:
			r3 siskin-test.r3

		Exits with 1 if any test failed, so it can gate CI.
	}
]

import %prebol.reb
msvc:   import %siskin-msvc.reb
xcode:  import %siskin-xcode.reb
mmake:  import %siskin-make.reb
siskin: import %siskin.reb

;;=============================================================================
;; Minimal self-contained harness
;;=============================================================================

test-count: 0
fail-count: 0
failed: copy []

group: func ["Starts a named group of tests" name [string!]][
	print ajoin [lf as-yellow "== " as-yellow name]
]

;; NOTE: plain `func` with explicit locals - `function` would collect the
;; counter set-words as locals and the totals would never move.
;;
;; A test block must EVALUATE to true; anything else counts as a failure and
;; is printed as the detail, so a check can hand back a string saying what
;; went wrong. Never use `return` inside one.
--test--: func [
	"Passes when the code block evaluates to true"
	name [string!]
	code [block!]
	/local result
][
	test-count: test-count + 1
	result: try code
	case [
		error? :result [
			fail-count: fail-count + 1
			append failed name
			print [as-red "[FAIL]" name]
			print [as-red "      " mold/flat :result]
		]
		:result = true [
			print [as-green "[ ok ]" name]
		]
		true [
			fail-count: fail-count + 1
			append failed name
			print [as-red "[FAIL]" name "=>" either string? :result [:result][mold/flat/part :result 80]]
		]
	]
	:result
]

;; Compares a result with what it should be and hands back the actual value
;; when they differ, so the failure line shows it.
is?: func ["Compares a value with the expected one" value expected][
	any [value == expected  ajoin ["got " mold/flat value]]
]

;; Checks that the text contains the part and hands back both when it does not.
has?: func ["Checks that a string contains a part" text [string!] part [string!]][
	any [
		did find text part
		ajoin ["missing " mold part " in " mold/flat text]
	]
]

summary: does [
	print ajoin [lf as-yellow "-----------------------------------------------------------------------------"]
	print [
		"tests:" test-count
		as-green ajoin ["passed: " test-count - fail-count]
		either fail-count > 0 [as-red ajoin ["failed: " fail-count]][ajoin ["failed: " fail-count]]
	]
	if fail-count > 0 [
		print as-red ajoin ["^/Failed tests:^/  " mold/flat failed]
	]
	print ""
	quit/return either fail-count > 0 [1][0]
]

base: what-dir
spec: make map! reduce ['root base]
set-env "SISKIN_TEST_VAR" "hello"
;; `do-args` normally sets it; needed by `host-windows?`
extend system 'real-platform system/platform

;;=============================================================================
group "Pre-build: `do` arguments"
;;=============================================================================

;; `none` args must be consumed, else the following command is swallowed
code: reduce ['do %a.reb none 'do %b.reb "x"]

--test-- "sh: do without args"           [has? out: siskin/form-sh-pre-build spec copy/deep code "a.reb"]
--test-- "sh: command after none args"   [has? out "b.reb"]
--test-- "sh: string args"               [has? out {["x"]}]

--test-- "msvc: do without args"         [has? out: msvc/form-pre-post-build copy/deep code base "a.reb"]
--test-- "msvc: command after none args" [has? out "b.reb"]
--test-- "msvc: string args"             [has? out {[\"x\"]}]

;;=============================================================================
group "Pre-build: dir tracking"
;;=============================================================================

siskin/emit-reset base
--test-- "emit-pushd relative"        [is? siskin/emit-pushd %a/ join base %a/]
--test-- "emit-pushd nested relative" [is? siskin/emit-pushd %b/ join base %a/b/]
--test-- "emit-popd to parent"        [is? siskin/emit-popd join base %a/]
--test-- "emit-popd to base"          [is? siskin/emit-popd base]
--test-- "emit-pushd absolute"        [is? siskin/emit-pushd %/x/ %/x/]
--test-- "emit-popd from absolute"    [is? siskin/emit-popd base]

--test-- "emit-reset sets the base" [
	siskin/emit-reset %/x/
	is? siskin/emit-popd %/x/
]

sh-cd: func [dir][ajoin ["cd " siskin/quote-sh-arg siskin/to-posix-file dir]]
--test-- "sh: pushd" [
	out: siskin/form-sh-pre-build spec [pushd %sub/ popd]
	has? out sh-cd join base %sub/
]
--test-- "sh: popd" [
	any [
		did find/last out sh-cd base
		ajoin ["got " mold/flat out]
	]
]
--test-- "sh: root with spaces is quoted" [
	out: siskin/form-sh-pre-build make map! reduce ['root join base %"a b/"] []
	has? out sh-cd join base %"a b/"
]
--test-- "sh: popd returns to spec/root, not what-dir" [
	out: siskin/form-sh-pre-build make map! reduce ['root join base %r/] [pushd %sub/ popd]
	all [
		true = has? out sh-cd join base %r/sub/
		true = any [
			did find/last out sh-cd join base %r/
			ajoin ["got " mold/flat out]
		]
	]
]
--test-- "msvc: cmd with dir" [
	out: msvc/form-pre-post-build [cmd %sub/ "echo x"] base
	has? out msvc/escape-msbuild msvc/cd-cmd join base %sub/
]
--test-- "msvc: cmd dir relative to the start dir" [
	out: msvc/form-pre-post-build [cmd %sub/ "echo x"] join base %r/
	has? out msvc/escape-msbuild msvc/cd-cmd join base %r/sub/
]

--test-- "msvc: mkdir-cmd" [
	is? msvc/mkdir-cmd %/c/a%25b/ {IF NOT EXIST "c:\a%%b\" MKDIR "c:\a%%b\"}
]
--test-- "msvc: cmd creates its dir before entering it" [
	out: msvc/form-pre-post-build [cmd %sub/ "echo x"] base
	all [
		p1: find out msvc/escape-msbuild msvc/mkdir-cmd join base %sub/
		p2: find out msvc/escape-msbuild msvc/cd-cmd join base %sub/
		true = any [(index? p1) < (index? p2)  "mkdir is not before cd"]
	]
]

;;=============================================================================
group "Pre-build: command quoting"
;;=============================================================================

--test-- "sh: single quotes"         [is? siskin/quote-sh-arg {a'b $X `c`} {'a'\''b $X `c`'}]
--test-- "cmd: spaces"               [is? siskin/quote-cmd-arg {a b}       {"a b"}]
--test-- "cmd: embedded quotes"      [is? siskin/quote-cmd-arg {say "hi"}  {"say \"hi\""}]
--test-- "cmd: special out of quote" [is? siskin/quote-cmd-arg {a"&b"}     {"a\"^^&b\""}]
--test-- "cmd: percent"              [is? siskin/quote-cmd-arg {50%}       {"50%%"}]
--test-- "cmd: trailing backslash"   [is? siskin/quote-cmd-arg {c:\dir\}   {"c:\dir\\"}]

--test-- "r3 runner, sh" [
	has? siskin/form-do-cmd/as %x.r3 [a "b" %c] 'sh 'r3 {--do 'do/args %x.r3 [a "b" %c]'}
]
--test-- "Siskin runner, sh" [
	has? siskin/form-do-cmd/as %x.r3 [a "b" %c] 'sh 'Siskin {--script 'x.r3' --args '[a "b" %c]'}
]
--test-- "Siskin runner, no args" [
	has? siskin/form-do-cmd/as %x.r3 none 'sh 'Siskin {--args '[]'}
]
--test-- "r3 runner, cmd" [
	has? siskin/form-do-cmd/as %x.r3 [a "b" %c] 'cmd 'r3 {--do "do/args %%x.r3 [a \"b\" %%c]"}
]
--test-- "env expanded at generation" [
	has? siskin/form-do-cmd/as %x.r3 "$SISKIN_TEST_VAR" 'sh 'r3 {["hello"]}
]
--test-- "Siskin runner args round trip" [
	is? mold second siskin/take-script-args reduce [
		"--script" "/x.r3" "--args" mold/flat siskin/prep-do-args {c:\dir\spec.reb}
	] {["c:\dir\spec.reb"]}
]
;; the command differs by runner: Siskin exe uses `--script` (plain path, no `%`),
;; plain Rebol uses `--do` (`%a.reb` -> batch `%%` -> MSBuild `%25%25`)
--test-- "msvc: escaped for MSBuild/XML" [
	out: msvc/form-pre-post-build reduce ['do %a.reb "x &y"] base
	all [
		true = has? out "&amp;y"
		none? find out "%a.reb"   ;; a % must never be left unescaped
		true = either 'Siskin = system/product [
			has? out "--script"
		][	has? out "%25%25a.reb" ]
	]
]

;;=============================================================================
group "Pre-build: script file"
;;=============================================================================

tmp-dir: make-dir %tmp-siskin-test/
;; NOTE: a failing `chmod` quits the whole run (eval-cmd), which also means a failure
--test-- "write-sh-pre-build: chmod follows the host, not --platform" [
	real: system/platform
	unprotect 'system/platform
	system/platform: either real = 'Windows ['Linux]['Windows]
	f: try [siskin/write-sh-pre-build spec tmp-dir]
	system/platform: real
	case [
		error? f [f]
		real = 'Windows [true]
		'else [
			out: copy ""
			call/shell/wait/output ajoin ["test -x " siskin/quote-sh-arg siskin/to-posix-file f " && echo yes"] out
			any [did find out "yes" "script is not executable"]
		]
	]
]
try [delete f delete tmp-dir]


;;=============================================================================
group "Pre-build: MSVC commands"
;;=============================================================================

count-of: func [text [string!] part [string!] /local n][
	n: 0
	while [text: find/tail text part][n: n + 1]
	n
]
--test-- "msvc: one <Command> for all commands" [
	out: msvc/form-pre-post-build [
		cmd %sub/ "echo a"
		call %x.bat
		python %x.py
		Rebol2 "print 1"
		pushd %p/
		popd
	] base
	is? count-of out "<Command>" 1
]
--test-- "msvc: cmd lines escaped" [has? msvc/form-pre-post-build [cmd _ "echo a & b"] base "echo a &amp; b"]
--test-- "msvc: call"              [has? msvc/form-pre-post-build [call %x.bat] base {CALL "x.bat"}]
--test-- "msvc: python"            [has? msvc/form-pre-post-build [python %x.py] base {python "x.py"}]
--test-- "msvc: Rebol2"            [has? msvc/form-pre-post-build [Rebol2 "print 1"] base {-csw "print 1"}]
--test-- "msvc: pushd/popd" [
	out: msvc/form-pre-post-build [pushd %p/ popd] base
	all [
		true = has? out msvc/escape-msbuild msvc/cd-cmd join base %p/
		true = any [
			did find/last out msvc/escape-msbuild msvc/cd-cmd base
			ajoin ["got " mold/flat out]
		]
	]
]
--test-- "msvc: cd-cmd escapes percent" [is? msvc/cd-cmd %/c/a%25b/ {CD /D "c:\a%%b\"}]
--test-- "get-env-file" [
	all [
		true = is? siskin/get-env-file "SISKIN_NO_SUCH_VAR" none
		true = is? siskin/get-env-file "SISKIN_TEST_VAR" %hello
	]
]

;;=============================================================================
group "Pre-build: unknown commands"
;;=============================================================================

--test-- "next-pre-build-cmd" [
	b: [
		foo 1 2
		bar
	]
	is? index? siskin/next-pre-build-cmd b 4
]
--test-- "next-pre-build-cmd at the last command" [
	b: [
		foo 1 2
	]
	tail? siskin/next-pre-build-cmd b
]
--test-- "sh: command after unknown one is kept" [
	has? siskin/form-sh-pre-build spec [
		foo 1 2
		do %a.reb _
	] "a.reb"
]
--test-- "msvc: command after unknown one is kept" [
	has? msvc/form-pre-post-build [
		foo 1 2
		do %a.reb _
	] base "a.reb"
]

;;=============================================================================
group "Pre-build: do [code]"
;;=============================================================================

--test-- "warn-do-code message" [has? siskin/warn-do-code [print 1] "use `do %file`"]
--test-- "sh: do [code] not emitted, next command kept" [
	out: siskin/form-sh-pre-build spec [
		do [print 1]
		do %a.reb _
	]
	all [
		none? find out "print 1"
		true = has? out "a.reb"
	]
]
--test-- "msvc: do [code] not emitted, next command kept" [
	out: msvc/form-pre-post-build [
		do [print 1]
		do %a.reb _
	] base
	all [
		none? find out "print 1"
		true = has? out "a.reb"
	]
]

;;=============================================================================
group "Pre-build: sh cmd/call"
;;=============================================================================

--test-- "sh: cmd lines" [
	has? siskin/form-sh-pre-build spec [cmd _ "echo a^/  echo b  "] "^/echo a^/echo b"
]
--test-- "sh: cmd expands env" [
	has? siskin/form-sh-pre-build spec [cmd _ "echo $SISKIN_TEST_VAR"] "^/echo hello"
]
--test-- "sh: cmd with dir" [
	out: siskin/form-sh-pre-build spec [cmd %sub/ "echo x"]
	all [
		true = has? out ajoin ["mkdir -p " siskin/quote-sh-arg siskin/to-posix-file join base %sub/]
		true = has? out sh-cd join base %sub/
		true = has? out "^/echo x"
		true = any [
			did find/last out sh-cd base
			ajoin ["got " mold/flat out]
		]
	]
]
--test-- "sh: call" [has? siskin/form-sh-pre-build spec [call %x.sh] "^/sh 'x.sh'"]


;;=============================================================================
group "Defines"
;;=============================================================================

--test-- "normalize-defines unescapes legacy \^" and forms words" [
	m: make map! reduce ['defines reduce [{A=\"x\"} 'B]]
	siskin/normalize-defines m
	is? mold m/defines {[{A="x"} "B"]}
]
--test-- "native flags (sh)" [
	is? siskin/form-define-flags/posix [{V="1.0"} "B"] { '-DV="1.0"' '-DB'}
]
--test-- "cmd line quoting keeps %" [is? siskin/quote-cmd-arg/line {50%} {"50%"}]
--test-- "msvc define"  [is? msvc/form-define {V="1.0" & x} {V="1.0" &amp; x}]
--test-- "xcode define" [is? xcode/form-define {V="1.0"} {"V=\\\"1.0\\\""}]
--test-- "make define"  [is? mmake/form-define {V="$x"} {'-DV="$$x"'}]
--test-- "make flags keep $ for the shell" [
	is? mmake/form-flags {-Wl,-rpath,'$ORIGIN' } {-Wl,-rpath,'$$ORIGIN' }
]
--test-- "make flags none" [is? mmake/form-flags none ""]


;;=============================================================================
group "Makefile paths"
;;=============================================================================

--test-- "make-path escapes space, # and $" [
	is? mmake/make-path %"a b/c#d$e" {a\ b/c\#d$$e}
]
--test-- "form-include quotes for sh" [
	is? mmake/form-include %"../a b/" {'-I../a b/'}
]


;;=============================================================================
group "MSVC paths"
;;=============================================================================

--test-- "msvc: form-path escapes for MSBuild and XML" [
	is? msvc/form-path %"a&b/c$d%3Be%25f" {a&amp;b\c%24d%3Be%25f}
]
--test-- "msvc: form-path plain path unchanged" [
	is? msvc/form-path %src/main.c {src\main.c}
]


;;=============================================================================
group "Shared helpers"
;;=============================================================================

--test-- "get-relative-path to sibling dir"    [is? siskin/get-relative-path %/p/src/a.c %/p/msvc/ %../src/a.c]
--test-- "get-relative-path in same dir"       [is? siskin/get-relative-path %/p/a.c     %/p/      %a.c]
--test-- "get-relative-path two levels up"     [is? siskin/get-relative-path %/x/y.c     %/p/q/    %../../x/y.c]
--test-- "get-relative-path base without slash"[is? siskin/get-relative-path %/p/src/a.c %/p/msvc  %../src/a.c]

--test-- "to-posix-file has no backslashes" [
	f: siskin/to-posix-file %/c/some/dir/file.c
	any [not find f #"\"  ajoin ["got " mold f]]
]
--test-- "to-posix-file does not quote" [
	f: siskin/to-posix-file %"/c/a b/c.c"
	any [not find f #"^""  ajoin ["got " mold f]]
]

foreach mod [msvc mmake xcode] [
	--test-- ajoin [mod ": no own get-relative-path"] compose [
		none? in system/modules/(mod) 'get-relative-path
	]
]
foreach mod [mmake xcode] [
	--test-- ajoin [mod ": no own pre-build emitter"] compose [
		all [
			none? in system/modules/(mod) 'form-pre-post-build
			none? in system/modules/(mod) 'escaped-args
		]
	]
]

--test-- "xcode: product path escaped" [is? xcode/pbx-string {my "app"} {"my \"app\""}]

--test-- "to-local-file quotes spaces" [
	is? siskin/to-local-file %"a b" ajoin [#"^"" lib/to-local-file %"a b" #"^""]
]
--test-- "to-local-file/no-quote"   [is? siskin/to-local-file/no-quote %"a b" lib/to-local-file %"a b"]
--test-- "to-local-file plain path" [is? siskin/to-local-file %ab lib/to-local-file %ab]

--test-- "unquote-sh" [is? siskin/unquote-sh {S="\"a b\"" P=C:\\x} {S="a b" P=C:\x}]
--test-- "normalize-defines legacy shell quoting" [
	m: make map! reduce ['defines reduce [
		{STR_VALUE="\"Some string\""}
		{OPT_INCLUDE=\"opt-include.h\"}
		{A="raw"}
	]]
	siskin/normalize-defines m
	is? mold m/defines {[{STR_VALUE="Some string"} {OPT_INCLUDE="opt-include.h"} {A="raw"}]}
]


;;=============================================================================
group "escape-chars"
;;=============================================================================

esc: #[#"\" "\\" #"^"" {\"}]
--test-- "escape-chars replaces"       [is? siskin/escape-chars {a"b\c} esc {a\"b\\c}]
--test-- "escape-chars cached table"   [is? siskin/escape-chars {"} esc {\"}]   ;; 2nd use of the same map
--test-- "escape-chars nothing to do"  [is? siskin/escape-chars "abc" esc "abc"]
--test-- "escape-chars empty string"   [is? siskin/escape-chars "" esc ""]
--test-- "escape-chars returns a copy" [s: "abc"  not same? s siskin/escape-chars s esc]
--test-- "escape-chars single pass" [
	is? siskin/escape-chars "a;&b" #[#";" "%3B" #"&" "&amp;"] "a%3B&amp;b"
]
--test-- "escape-chars other table, other charset" [
	is? siskin/escape-chars {a"b} #[#"a" "A"] {A"b}
]

;;=============================================================================
group "do arguments"
;;=============================================================================

--test-- "prep-do-args none" [is? siskin/prep-do-args none none]
--test-- "prep-do-args keeps a string as one value" [
	is? mold siskin/prep-do-args {a "b c" 1 %f} {[{a "b c" 1 %f}]}
]
--test-- "prep-do-args expands env in a string" [
	is? mold siskin/prep-do-args {$SISKIN_TEST_VAR x} {["hello x"]}
]
--test-- "prep-do-args keeps a path string" [
	is? mold siskin/prep-do-args {c:\dir\spec.reb} {["c:\dir\spec.reb"]}
]
--test-- "prep-do-args expands env in block strings" [
	is? mold siskin/prep-do-args ["$SISKIN_TEST_VAR" x %f] {["hello" x %f]}
]
--test-- "prep-do-args keeps the input untouched" [
	s: "$SISKIN_TEST_VAR"
	siskin/prep-do-args reduce [s]
	siskin/prep-do-args s
	is? s "$SISKIN_TEST_VAR"
]

sa: func [args][mold siskin/take-script-args args]
--test-- "no --args"                    [is? sa ["--script" "/x.r3" "a"]         {[%/x.r3 ["a"]]}]
--test-- "molded block"                 [is? sa ["--script" "/x.r3" "--args" {[a "b c" %f]}] {[%/x.r3 [a "b c" %f]]}]
--test-- "molded string stays a string" [is? sa ["--script" "/x.r3" "--args" {"a %f"}]       {[%/x.r3 ["a %f"]]}]
--test-- "molded string not expanded again" [
	is? sa ["--script" "/x.r3" "--args" {"$SISKIN_TEST_VAR"}] {[%/x.r3 ["$SISKIN_TEST_VAR"]]}
]
--test-- "molded block not expanded again" [
	is? sa ["--script" "/x.r3" "--args" {["$SISKIN_TEST_VAR"]}] {[%/x.r3 ["$SISKIN_TEST_VAR"]]}
]
--test-- "unmolded legacy value"        [is? sa ["--script" "/x.r3" "--args" {a b c}]         {[%/x.r3 [a b c]]}]
--test-- "extra argv kept"              [is? sa ["--script" "/x.r3" "--args" {[a]} "%b"]      {[%/x.r3 [a "%b"]]}]
--test-- "relative script path"         [
	is? first siskin/take-script-args ["--script" "x.r3"] join system/options/path %x.r3
]


;;=============================================================================
group "--script exit code"
;;=============================================================================

;; Each test runs `--script` in a new process, so its exit code can be checked.
script-dir: clean-path make-dir %tmp-siskin-script/
script-out: copy ""
script-err: copy ""
siskin-script: func [
	"Runs `--script` with the test script body in a new process; returns its exit code"
	body [string!]
	/args a [string!] "Command line args after the script"
	/local test launch cmd
][
	write test: join script-dir %test.r3 body
	cmd: either 'Siskin = system/product [
		ajoin [to-local-file system/options/boot " --script " to-local-file test]
	][
		;; plain Rebol: the launcher is the top-level script and starts Siskin like the exe does
		write launch: join script-dir %launch.r3 ajoin [
			"Rebol []^/"
			"import " mold clean-path %prebol.reb "^/"
			"import " mold clean-path %siskin-msvc.reb "^/"
			"import " mold clean-path %siskin-xcode.reb "^/"
			"import " mold clean-path %siskin-make.reb "^/"
			"import " mold clean-path %siskin.reb "^/"
			"system/modules/siskin/do-args^/quit^/"
		]
		ajoin [to-local-file system/options/boot SP to-local-file launch " --script " to-local-file test]
	]
	if args [append append cmd SP a]
	clear script-out
	clear script-err
	call/shell/output/error/input cmd script-out script-err none
]
--test-- "--script: quit/return code is the exit code" [is? siskin-script {Rebol [] quit/return 3} 3]
--test-- "--script: quit from a function"              [is? siskin-script {Rebol [] f: does [quit/return 5] f} 5]
--test-- "--script: quit in a private script" [is? siskin-script {Rebol [type: private] quit/return 4} 4]
--test-- "--script: normal end is 0" [
	all [
		true = is? siskin-script {Rebol [] print "done"} 0
		true = has? script-out "done"
	]
]
--test-- "--script: an error is 1" [is? siskin-script {Rebol [] 1 / 0} 1]
--test-- "--script: args reach the script" [
	is? siskin-script/args {Rebol [] quit/return either system/script/args = ["x" "y"] [0][2]} "x y" 0
]
--test-- "--script: header in system/script" [
	is? siskin-script {Rebol [title: "T"] quit/return either system/script/title = "T" [0][2]} 0
]
--test-- "--script: runs in the script's dir" [
	is? siskin-script {Rebol [] quit/return either exists? %test.r3 [0][2]} 0
]
try [delete-dir script-dir]

;;=============================================================================
group "eval-code"
;;=============================================================================

hits: 0
--test-- "do [code] evaluates only its own block" [
	siskin/eval-code make map! [] reduce [
		'do [set 'hits hits + 1]
		'do [set 'hits hits + 10]
	]
	is? hits 11
]

;;=============================================================================
group "MSVC cppflags"
;;=============================================================================

--test-- "msvc: -std=c++20" [
	is? msvc/form-cpp-settings "-std=c++20 " "<LanguageStandard>stdcpp20</LanguageStandard>"
]
--test-- "msvc: -std=gnu++17" [
	is? msvc/form-cpp-settings "-std=gnu++17 " "<LanguageStandard>stdcpp17</LanguageStandard>"
]
--test-- "msvc: /std:c++latest" [
	is? msvc/form-cpp-settings "/std:c++latest " "<LanguageStandard>stdcpplatest</LanguageStandard>"
]
--test-- "msvc: native cl options kept" [
	is? msvc/form-cpp-settings "-std=c++20 /Zc:__cplusplus " {<LanguageStandard>stdcpp20</LanguageStandard><AdditionalOptions>/Zc:__cplusplus %(AdditionalOptions)</AdditionalOptions>}
]
--test-- "msvc: gcc-only cppflag ignored" [is? msvc/form-cpp-settings "-fno-rtti " ""]
--test-- "msvc: no cppflags"              [is? msvc/form-cpp-settings none ""]
--test-- "msvc: C++ item gets settings" [
	is? msvc/form-cl-item %src/a.cpp "<X/>" {    <ClCompile Include="src\a.cpp"><X/></ClCompile>^/}
]
--test-- "msvc: C item does not" [
	is? msvc/form-cl-item %src/a.c "<X/>" {    <ClCompile Include="src\a.c" />^/}
]

;;=============================================================================
group "MSVC cflags"
;;=============================================================================

--test-- "msvc: no cflags" [is? msvc/form-c-settings none ["" "Full" ""]]
--test-- "msvc: -std=c11" [
	is? msvc/form-c-settings "-std=c11 " [
		"^/^-  <LanguageStandard_C>stdc11</LanguageStandard_C>" "Full"
		"^/^-  <LanguageStandard_C>stdc11</LanguageStandard_C>"
	]
]
--test-- "msvc: -std=gnu17" [
	is? first msvc/form-c-settings "-std=gnu17 " "^/^-  <LanguageStandard_C>stdc17</LanguageStandard_C>"
]
--test-- "msvc: -std=c99 uses the default" [is? first msvc/form-c-settings "-std=c99 " ""]
--test-- "msvc: -Os"    [is? second msvc/form-c-settings "-Os "    "MinSpace"]
--test-- "msvc: -O2"    [is? second msvc/form-c-settings "-O2 "    "MaxSpeed"]
--test-- "msvc: -O0"    [is? second msvc/form-c-settings "-O0 "    "Disabled"]
--test-- "msvc: last -O wins" [is? second msvc/form-c-settings "-O3 -Os " "MinSpace"]
--test-- "msvc: arch and gcc-only flags ignored" [
	is? msvc/form-c-settings "-m64 -fno-strict-aliasing -Wall " ["" "Full" ""]
]
--test-- "msvc: native cl options kept" [
	is? first msvc/form-c-settings "/utf-8 /W4 " "^/^-  <AdditionalOptions>/utf-8 /W4 %(AdditionalOptions)</AdditionalOptions>"
]
--test-- "msvc: native cl options kept in Debug" [
	is? third msvc/form-c-settings "/utf-8 /W4 " "^/^-  <AdditionalOptions>/utf-8 /W4 %(AdditionalOptions)</AdditionalOptions>"
]
--test-- "msvc: native optimizations only in Release" [
	set [cs: opt: dcs:] msvc/form-c-settings "/O2 /GL /W4 "
	all [
		true = has? cs ">/O2 /GL /W4 %(AdditionalOptions)"
		true = is? dcs "^/^-  <AdditionalOptions>/W4 %(AdditionalOptions)</AdditionalOptions>"
	]
]
--test-- "msvc: only optimizations gives no Debug options" [is? third msvc/form-c-settings "/O2 " ""]
--test-- "msvc: template uses the settings" [
	all [
		true = is? count-of msvc/vcxproj "#C-SETTINGS#" 1
		true = is? count-of msvc/vcxproj "#C-SETTINGS-DEBUG#" 1
		true = is? count-of msvc/vcxproj "<Optimization>#OPTIMIZATION#</Optimization>" 1
	]
]
--test-- "msvc: settings rendered in both configurations" [
	set [cs: opt: dcs:] msvc/form-c-settings "-Os /utf-8 /O1 "
	out: reword/escape msvc/vcxproj make map! reduce [
		'C-SETTINGS cs 'OPTIMIZATION opt 'C-SETTINGS-DEBUG dcs
	] [#"#" #"#"]
	all [
		true = is? count-of out "<AdditionalOptions>/utf-8 /O1 %(AdditionalOptions)</AdditionalOptions>" 1  ;; Release
		true = is? count-of out "<AdditionalOptions>/utf-8 %(AdditionalOptions)</AdditionalOptions>" 1      ;; Debug
		true = has? out "<Optimization>MinSpace</Optimization>"
		true = has? out "<Optimization>Disabled</Optimization>"   ;; Debug stays unoptimized
	]
]

;;=============================================================================
group "MSVC lflags"
;;=============================================================================

--test-- "msvc: no lflags" [is? mold msvc/form-link-settings none none {["" [] [] ""]}]
--test-- "msvc: handled and compile flags skipped" [
	is? mold msvc/form-link-settings "-mwindows -shared -Os -m64 " "-Os -m64 " {["" [] [] ""]}
]
--test-- "msvc: native link options kept" [
	is? first msvc/form-link-settings "/LTCG /NODEFAULTLIB:libcmt " none "/LTCG /NODEFAULTLIB:libcmt "
]
--test-- "msvc: -Wl, native options kept" [
	is? first msvc/form-link-settings "-Wl,/OPT:REF,--as-needed " none "/OPT:REF "
]
--test-- "msvc: -l becomes a .lib, CRT libs skipped" [
	is? second msvc/form-link-settings "-lfoo -lbar.lib -lm -lc " none ["foo.lib" "bar.lib"]
]
--test-- "msvc: -L becomes a library dir" [
	is? third msvc/form-link-settings "-Llib/x64 " none [%lib/x64]
]
--test-- "msvc: -L is not taken as -l" [
	is? mold msvc/form-link-settings "-Lx -ly " none {["" ["y.lib"] [%x] ""]}
]
--test-- "msvc: unknown lflags ignored" [
	is? mold msvc/form-link-settings "-rdynamic -pthread " none {["" [] [] ""]}
]
--test-- "msvc: link options escaped" [
	is? first msvc/form-link-settings "/DEF:a;b.def " none "/DEF:a%3Bb.def "
]
--test-- "msvc: link optimizations not in Debug" [
	is? fourth msvc/form-link-settings "/LTCG /NODEFAULTLIB:libcmt -Wl,/OPT:REF,/OPT:ICF /DEBUG:NONE " none "/NODEFAULTLIB:libcmt "
]
--test-- "msvc: Debug link options escaped" [
	is? fourth msvc/form-link-settings "/DEF:a;b.def " none "/DEF:a%3Bb.def "
]

;;=============================================================================
group "Xcode cflags/cppflags"
;;=============================================================================

T4: "^-^-^-^-"
--test-- "xcode: no flags" [is? xcode/form-c-settings none none ["" "2" ""]]
--test-- "xcode: first -W flag is kept" [
	is? third xcode/form-c-settings "-Wall -Wextra " none ajoin [{"-Wall",^/} T4 {^-"-Wextra",}]
]
--test-- "xcode: last -O wins"   [is? second xcode/form-c-settings "-O3 -Os " none "s"]
--test-- "xcode: -O means -O1"   [is? second xcode/form-c-settings "-O " none "1"]
--test-- "xcode: -Ofast"         [is? second xcode/form-c-settings "-Ofast " none "fast"]
--test-- "xcode: invalid -O ignored" [is? second xcode/form-c-settings "-Ox " none "2"]
--test-- "xcode: -std= in cflags" [
	is? first xcode/form-c-settings "-std=c11 " none ajoin ["^/" T4 {GCC_C_LANGUAGE_STANDARD = "c11";}]
]
--test-- "xcode: -std= in cppflags" [
	is? first xcode/form-c-settings none "-std=c++20 " ajoin ["^/" T4 {CLANG_CXX_LANGUAGE_STANDARD = "c++20";}]
]
--test-- "xcode: arch flags skipped, others to OTHER_CFLAGS" [
	is? first xcode/form-c-settings "-m64 -mmacosx-version-min=11.0 -fno-strict-aliasing " none
		ajoin ["^/" T4 "OTHER_CFLAGS = (^/" T4 {^-"-fno-strict-aliasing",^/} T4 ");"]
]
--test-- "xcode: other cppflags keep the cflags" [
	is? first xcode/form-c-settings none "-fno-rtti " ajoin [
		"^/" T4 "OTHER_CPLUSPLUSFLAGS = (^/"
		T4 {^-"$(OTHER_CFLAGS)",^/} T4 {^-"-fno-rtti",^/} T4 ");"
	]
]
--test-- "xcode: flags escaped" [
	has? first xcode/form-c-settings {-DA="b" } none {"-DA=\\\"b\\\"",}
]
--test-- "xcode: template uses the settings in both target configs" [
	all [
		true = is? count-of xcode/project.pbxproj "#TARGET-SETTINGS#" 2
		true = is? count-of xcode/project.pbxproj "#WARNING_CFLAGS#" 2
	]
]

;;=============================================================================
group "Xcode lflags"
;;=============================================================================

--test-- "xcode: no lflags" [is? xcode/form-link-flags none none []]
--test-- "xcode: handled and compile flags skipped" [
	is? xcode/form-link-flags "-shared -s -Os -m64 -mmacosx-version-min=11.0 " "-Os -m64 " []
]
--test-- "xcode: other lflags kept" [
	is? xcode/form-link-flags "-Wl,-dead_strip -framework Cocoa -Llib -lz " none
		["-Wl,-dead_strip" "-framework" "Cocoa" "-Llib" "-lz"]
]
--test-- "xcode: lflags formed as OTHER_LDFLAGS items" [
	is? xcode/form-items xcode/form-link-flags "-lz " none ajoin [T4 {^-"-lz",^/}]
]

;;=============================================================================
group "macOS install name"
;;=============================================================================

--test-- "move-target to a file" [
	is? siskin/move-target %/a/libx.dylib %/b/liby.dylib %/b/liby.dylib
]
--test-- "move-target to a dir keeps the name" [
	is? siskin/move-target %/a/libx.dylib %/b/ %/b/libx.dylib
]
--test-- "move-target to an existing dir without slash" [
	d: make-dir %tmp-siskin-mt/
	r: siskin/move-target %/a/libx.dylib clean-path %tmp-siskin-mt
	try [delete-dir d]
	is? r join clean-path %tmp-siskin-mt/ %libx.dylib
]
--test-- "install-name-cmd" [
	;; the path form follows the host (the command itself runs only on macOS)
	is? siskin/install-name-cmd %"/a b/libx.dylib" %liby.dylib ajoin [
		{install_name_tool -id '@rpath/liby.dylib' }
		siskin/quote-sh-arg siskin/to-posix-file %"/a b/libx.dylib"
	]
]
;; pretend macOS without running anything (eval-cmd does nothing when no-eval?)
real-host: system/real-platform
system/real-platform: 'macOS
siskin/nest-context/no-eval?: true
--test-- "fix-install-name for a dylib" [
	true = siskin/fix-install-name make map! [lflags: "-shared "] %/a/x.dylib
]
--test-- "fix-install-name only for dylibs" [
	not siskin/fix-install-name make map! [lflags: ""] %/a/x.so
]
--test-- "fix-install-name keeps the user's -install_name" [
	not siskin/fix-install-name make map! [lflags: "-install_name @loader_path/x.dylib "] %/a/x.dylib
]
system/real-platform: real-host
siskin/nest-context/no-eval?: false

;;=============================================================================
group "Coverage"
;;=============================================================================

cov-spec: does [make map! reduce ['cflags copy "-O2 " 'lflags copy "-shared " 'strip true 'upx true]]
--test-- "coverage flags added" [
	siskin/apply-coverage s: cov-spec
	all [
		true = is? s/cflags "-O2 --coverage -O0 -g "    ;; -O0 last, so it wins
		true = is? s/lflags "-shared --coverage -O0 -g "
		true = is? s/strip false
		true = is? s/upx false
	]
]
--test-- "coverage skipped for MSVC" [
	siskin/nest-context/force-compiler: @msvc
	siskin/apply-coverage s: cov-spec
	siskin/nest-context/force-compiler: none
	all [
		true = is? s/cflags "-O2 "
		true = is? s/strip true
	]
]
--test-- "--coverage is a known option" [did find siskin/all-options "--coverage"]
--test-- "xcode: -O0 from coverage is the optimization" [
	is? second xcode/form-c-settings "-O2 --coverage -O0 -g " none "0"
]
--test-- "xcode: --coverage reaches the linker" [
	is? xcode/form-link-flags "-shared --coverage -O0 -g " "-O2 --coverage -O0 -g " ["--coverage" "-g"]
]
--test-- "xcode: setting-flag?" [
	all [
		xcode/setting-flag? "-O2"
		xcode/setting-flag? "-Wall"
		xcode/setting-flag? "-std=c11"
		not xcode/setting-flag? "-Wl,-dead_strip"
		not xcode/setting-flag? "-fsanitize=address"
	]
]

;;=============================================================================
group "gcov"
;;=============================================================================

--test-- "--gcov is a known option" [did find siskin/all-options "--gcov"]
--test-- "detect-arch last flag wins" [
	all [
		true = is? siskin/detect-arch "-m64 -m32 " 'x32
		true = is? siskin/detect-arch "-m32 -m64 " 'x64
		true = is? siskin/detect-arch none system/build/arch
	]
]
--test-- "default-objects-dir" [
	is? siskin/default-objects-dir make map! [temp: %tmp/ compiler: gcc arch: x64] "my lib"
		as file! ajoin [%tmp/ lowercase form system/platform "-gcc-x64/my-lib/"]
]
--test-- "target-name" [
	all [
		true = is? siskin/target-name make map! [name: "x"] %x
		true = is? siskin/target-name make map! [name: "/a/b/x"] %x
		true = is? siskin/target-name make map! [] none
	]
]
--test-- "find-files" [
	d: make-dir/deep %tmp-siskin-gcno/a/b/
	write %tmp-siskin-gcno/m.c.gcno ""
	write %tmp-siskin-gcno/m.c.o ""
	write %tmp-siskin-gcno/a/b/f.c.gcno ""
	r: siskin/find-files %tmp-siskin-gcno/ %.gcno
	try [delete-dir %tmp-siskin-gcno/]
	is? r [%a/b/f.c.gcno %m.c.gcno]
]
--test-- "find-files in a missing dir" [is? siskin/find-files %tmp-siskin-none/ %.gcno []]
--test-- "delete-gcda" [
	d: make-dir/deep %tmp-siskin-gcda/a/
	write %tmp-siskin-gcda/m.c.gcda ""
	write %tmp-siskin-gcda/m.c.gcno ""
	write %tmp-siskin-gcda/a/f.c.gcda ""
	r: siskin/delete-gcda %tmp-siskin-gcda/
	left: siskin/find-files %tmp-siskin-gcda/ %.gcda
	gcno: siskin/find-files %tmp-siskin-gcda/ %.gcno
	try [delete-dir %tmp-siskin-gcda/]
	all [
		true = is? r [%a/f.c.gcda %m.c.gcda]
		true = is? left []
		true = is? gcno [%m.c.gcno]   ;; notes files are kept
	]
]
--test-- "gcov-cmd" [
	either siskin/host-macOS? [
		is? siskin/gcov-cmd 'gcc "xcrun llvm-cov gcov"
	][
		all [
			true = is? siskin/gcov-cmd 'gcc "gcov"
			true = is? siskin/gcov-cmd 'clang "llvm-cov gcov"
		]
	]
]
--test-- "do-gcov without coverage data" [
	not siskin/do-gcov make map! reduce ['name "no-such-target" 'compiler 'gcc 'temp %tmp-siskin-none/]
]

--test-- "gcov-int" [
	all [
		true = is? siskin/gcov-int "12"  12
		true = is? siskin/gcov-int "3*"  3
		true = is? siskin/gcov-int "#####" none
		true = is? siskin/gcov-int "-" none
	]
]
--test-- "merge-gcov-count" [
	all [
		true = is? siskin/merge-gcov-count "-" "-" "-"
		true = is? siskin/merge-gcov-count "2" "3" "5"
		true = is? siskin/merge-gcov-count "1*" "2" "3*"
		true = is? siskin/merge-gcov-count "#####" "4" "4"
		true = is? siskin/merge-gcov-count "-" "#####" "#####"
		true = is? siskin/merge-gcov-count "=====" "#####" "#####"
	]
]
gcov-out: {        -:    0:Source:main.c
        -:    1:#include "h.h"
       1*:    2:int main(){ return twice(1); }
        -:    0:Source:h.h
        1:    1:static inline int twice(int x){ return x*2; }
        -:    0:Source:f.c
    #####:    1:int f(int x){ return twice(x); }
        -:    0:Source:h.h
    #####:    1:static inline int twice(int x){ return x*2; }
}
--test-- "parse-gcov merges sources" [
	r: siskin/parse-gcov gcov-out make map! []
	all [
		true = is? sort keys-of r ["f.c" "h.h" "main.c"]
		true = is? r/("h.h") [["1" "static inline int twice(int x){ return x*2; }"]]
		true = is? r/("main.c")/2/1 "1*"
	]
]
--test-- "parse-gcov keeps colons in the source text" [
	r: siskin/parse-gcov {        -:    0:Source:a.c^/        2:    1:a: b: c;^/} make map! []
	is? r/("a.c") [["2" "a: b: c;"]]
]
--test-- "parse-gcov CRLF output" [
	r: siskin/parse-gcov {        -:    0:Source:a.c^M^/        2:    1:x;^M^/} make map! []
	is? r/("a.c") [["2" "x;"]]
]
--test-- "split-batches by count" [
	is? siskin/split-batches ["a" "b" "c" "d" "e"] 2 100 [["a" "b"] ["c" "d"] ["e"]]
]
--test-- "split-batches by length" [
	;; each value takes its length + 1 (space)
	is? siskin/split-batches ["aaa" "bbb" "ccc"] 10 8 [["aaa" "bbb"] ["ccc"]]
]
--test-- "split-batches long value alone" [
	is? siskin/split-batches ["a" "very-long-value" "b"] 10 5 [["a"] ["very-long-value"] ["b"]]
]
--test-- "split-batches empty" [is? siskin/split-batches [] 10 10 []]
--test-- "gcov-message-kind" [
	all [
		true = is? siskin/gcov-message-kind "/x/a.c.gcda:cannot open data file, assuming not executed" 'missing
		true = is? siskin/gcov-message-kind "/x/a-globals.c.gcno:no functions found" none
		true = is? siskin/gcov-message-kind "^M" none
		true = is? siskin/gcov-message-kind "/x/a.c.gcda:stamp mismatch with notes file" 'warning
	]
]
--test-- "gcov-summary" [
	is? siskin/gcov-summary [["-" "a"] ["3" "b"] ["#####" "c"] ["1*" "d"]] [2 3]
]
--test-- "form-gcov-report" [
	is? siskin/form-gcov-report "a.c" [["-" "x"] ["12" "y"]] ajoin [
		"        -:    0:Source:a.c^/"
		"        -:    1:x^/"
		"       12:    2:y^/"
	]
]
--test-- "gcov-report-file" [
	all [
		true = is? siskin/gcov-report-file "src/a.c" %src/a.c.gcov
		true = is? siskin/gcov-report-file "/usr/include/x.h" %_external/usr/include/x.h.gcov
		true = is? siskin/gcov-report-file "../lib/y.c" %_external/__/lib/y.c.gcov
	]
]
--test-- "form-gcov-row" [
	all [
		true = has? siskin/form-gcov-row "a.c" 1 3 "33.3%"
		true = has? siskin/form-gcov-row "a.c" 1 3 "1/3  a.c"
		true = has? siskin/form-gcov-row "h.h" 0 0 "-"
	]
]

--test-- "html-escape" [is? siskin/html-escape {a<b && "c">} {a&lt;b &amp;&amp; &quot;c&quot;&gt;}]
--test-- "gcov-html-file" [
	all [
		true = is? siskin/gcov-html-file "src/a.c" %src/a.c.html
		true = is? siskin/gcov-html-file "/usr/x.h" %_external/usr/x.h.html
	]
]
--test-- "gcov-level" [
	all [
		true = is? siskin/gcov-level 8 10 "hi"
		true = is? siskin/gcov-level 5 10 "med"
		true = is? siskin/gcov-level 1 10 "lo"
		true = is? siskin/gcov-level 0 0 "none"
	]
]
--test-- "form-gcov-html" [
	h: siskin/form-gcov-html "a.c" [["-" "x"] ["3" "y<1"] ["#####" "z"] ["1*" "w"]] "../"
	all [
		true = has? h {href="../coverage.css"}
		true = has? h {href="../index.html"}
		true = has? h "<tr id=L1><td class=n>1</td><td class=c></td><td class=t>x</td></tr>"
		true = has? h "<tr id=L2 class=h><td class=n>2</td><td class=c>3</td><td class=t>y&lt;1</td></tr>"
		true = has? h "<tr id=L3 class=m><td class=n>3</td><td class=c>0</td>"
		true = has? h "<tr id=L4 class=p><td class=n>4</td><td class=c>1</td>"
		true = has? h ">66.7%</b> (2/3)"
	]
]
--test-- "form-gcov-index" [
	h: siskin/form-gcov-index "lib" ["a&b.c" 1 2 "src/x.c" 0 0]
	all [
		true = has? h {<a href="a&amp;b.c.html">a&amp;b.c</a>}
		true = has? h {<a href="src/x.c.html">src/x.c</a>}
		true = has? h ">50.0%</b> (1/2)"
	]
]

--test-- "linked-gcno-files" [
	d: clean-path make-dir/deep %"tmp-siskin-linked/a b/"
	o: clean-path %tmp-siskin-linked/
	write o/objects.txt ajoin [
		lib/to-local-file o/m.c.o lf                                ;; absolute
		{"} lib/to-local-file o/("a b/f.c.o") {"} lf                ;; quoted (space)
		"/elsewhere/x.S" lf                                         ;; assembly
		"/other/dir/y.c.o" lf                                       ;; outside the dir
		lf
	]
	r: siskin/linked-gcno-files o
	try [delete-dir %tmp-siskin-linked/]
	is? r [%"a b/f.c.gcno" %m.c.gcno]
]


;;=============================================================================
group "Sanitizer"
;;=============================================================================

nc: siskin/nest-context
asan-host?: not find [Windows OpenBSD Haiku Turris] system/platform
asan-spec: does [make map! reduce ['compiler 'gcc 'cflags copy "" 'lflags copy ""]]

--test-- "sanitize: gcc supported" [
	either asan-host? [is? siskin/sanitize-blocker make map! [compiler: gcc] none][true]
]
--test-- "sanitize: versioned clang name" [
	either asan-host? [is? siskin/sanitize-blocker make map! [compiler: clang-18] none][true]
]
--test-- "sanitize: tcc not supported"      [string? siskin/sanitize-blocker make map! [compiler: tcc]]
--test-- "sanitize: clang-cl not supported" [string? siskin/sanitize-blocker make map! [compiler: clang-cl]]
--test-- "sanitize: no compiler"            [string? siskin/sanitize-blocker make map! []]
--test-- "sanitize: msvc project" [
	nc/force-compiler: @msvc
	r: siskin/sanitize-blocker make map! [compiler: clang]
	nc/force-compiler: none
	string? r
]
--test-- "apply-sanitize: off does nothing" [
	nc/sanitize?: false
	siskin/apply-sanitize m: asan-spec
	all [empty? m/cflags empty? m/lflags none? m/sanitize]
]
--test-- "apply-sanitize: flags" [
	either asan-host? [
		nc/sanitize?: true
		siskin/apply-sanitize m: asan-spec
		nc/sanitize?: false
		all [
			true = has? m/cflags "-fsanitize=address "
			true = has? m/lflags "-fsanitize=address "
			true = has? m/cflags "-fno-omit-frame-pointer "
			true = any [none? find m/lflags "-fno-omit" "frame-pointer flag in lflags"]
			true = is? m/sanitize true
		]
	][true]
]
--test-- "apply-sanitize: no duplicates" [
	either asan-host? [
		nc/sanitize?: true
		siskin/apply-sanitize m: asan-spec
		siskin/apply-sanitize m
		nc/sanitize?: false
		is? count-of m/cflags "-fsanitize=address" 1
	][true]
]
--test-- "apply-sanitize: unsupported leaves spec alone" [
	nc/sanitize?: true
	m: asan-spec  m/compiler: 'tcc
	siskin/apply-sanitize m
	nc/sanitize?: false
	all [empty? m/cflags none? m/sanitize]
]


;;=============================================================================
group "UPX"
;;=============================================================================

upx-called?: func [debug [logic!] /local orig called][
	called: false
	orig: :siskin/locate-tool
	siskin/locate-tool: func [tool arch /required][called: true none]
	siskin/debug?: debug
	try [siskin/do-upx %no-such-file]
	siskin/debug?: off
	siskin/locate-tool: :orig
	called
]
--test-- "do-upx skipped in the debug build" [any [not upx-called? on  "UPX was invoked"]]
--test-- "do-upx used in the release build"  [any [upx-called? off     "UPX was not invoked"]]


;;=============================================================================
group "Resource"
;;=============================================================================

rspec: make map! reduce ['objects %/c/tmp/obj/ 'resource %make/r3.rc 'rflags "" 'compiler 'gcc 'arch 'x64]
--test-- "resource-object for windres" [is? siskin/resource-object rspec 'windres %/c/tmp/obj/r3.rc.o]
--test-- "resource-object for llvm-rc" [is? siskin/resource-object rspec 'llvm-rc %/c/tmp/obj/r3.rc.res]

--test-- "windres cmd uses local paths" [
	t: siskin/resource-object rspec 'windres
	out: siskin/form-resource-cmd rspec 'windres %/c/bin/windres.exe t
	all [
		true = has? out ajoin [" " siskin/to-local-file %make/r3.rc " -O coff"]
		true = has? out ajoin ["-o " siskin/to-local-file t]
	]
]
--test-- "llvm-rc cmd: /FO before the input" [
	t: siskin/resource-object rspec 'llvm-rc
	has? siskin/form-resource-cmd rspec 'llvm-rc %/c/bin/llvm-rc.exe t
		ajoin ["/FO " siskin/to-local-file t " " siskin/to-local-file %make/r3.rc]
]
--test-- "gcc always uses windres" [
	rc: siskin/locate-resource-compiler rspec
	all [rc/1 = 'windres  file? rc/2]
]
--test-- "clang uses llvm-rc if found, else windres" [
	rspec/compiler: 'clang
	rc: siskin/locate-resource-compiler rspec
	rspec/compiler: 'gcc
	any [
		all [rc/1 = 'llvm-rc  'file = exists? rc/2]
		all [rc/1 = 'windres  file? rc/2]
		ajoin ["got " mold rc]
	]
]

;;=============================================================================
group "MSVC: no optimizations in Debug"
;;=============================================================================

--test-- "msvc: release-only options" [
	all [
		msvc/release-only-option? "/O2"
		msvc/release-only-option? "/GL"
		msvc/release-only-option? "/OPT:REF"
		msvc/release-only-option? "/LTCG"
		msvc/release-only-option? "/DEBUG:NONE"
		not msvc/release-only-option? "/openmp"
		not msvc/release-only-option? "/W4"
	]
]
--test-- "msvc: C++ optimizations only in Release" [
	cpp: msvc/form-cpp-settings "/O2 /EHsc"
	all [
		true = has? cpp "<AdditionalOptions>/EHsc %(AdditionalOptions)</AdditionalOptions>"
		true = has? cpp {<AdditionalOptions Condition="'$(Configuration)'=='Release'">/O2 %(AdditionalOptions)</AdditionalOptions>}
	]
]
--test-- "msvc: Debug template uses debug settings" [
	all [
		true = has? msvc/vcxproj "<DebugInformationFormat>#DEBUG-FORMAT#</DebugInformationFormat>"
		true = has? msvc/vcxproj "#C-SETTINGS-DEBUG#"
		true = has? msvc/vcxproj "<AdditionalOptions>#ADDITIONAL_OPTIONS_DEBUG# %(AdditionalOptions)"
		true = has? msvc/vcxproj "<LinkIncremental>true</LinkIncremental>"
	]
]

;;=============================================================================
group "Product file names"
;;=============================================================================

--test-- "add-default-extension adds when none"   [is? siskin/add-default-extension %agg %.dll %agg.dll]
--test-- "add-default-extension keeps own suffix" [is? siskin/add-default-extension %agg.rebx %.dll %agg.rebx]
--test-- "add-default-extension ignores dir dots" [is? siskin/add-default-extension %"a.b/c" %.dll %"a.b/c.dll"]

--test-- "xcode: shared gets .dylib" [
	is? mold xcode/product-file %agg "-shared " {[%agg.dylib "compiled.mach-o.dylib" mh_dylib]}
]
--test-- "xcode: shared keeps .rebx" [
	is? mold xcode/product-file %agg-macos.rebx "-shared " {[%agg-macos.rebx "compiled.mach-o.dylib" mh_dylib]}
]
--test-- "xcode: archive" [
	is? mold xcode/product-file %agg "-archive-only " {[%libagg.a "compiled.mach-o.objfile" staticlib]}
]
--test-- "xcode: executable unchanged" [
	is? mold xcode/product-file %agg "-O2 " {[%agg "compiled.mach-o.executable" mh_execute]}
]
--test-- "msvc: dll keeps own suffix" [
	is? mold msvc/target-props %agg-windows-x64.rebx "DynamicLibrary"
		mold reduce [%agg-windows-x64 "^/^-<TargetName>agg-windows-x64</TargetName>^/^-<TargetExt>.rebx</TargetExt>"]
]
--test-- "msvc: dll without suffix untouched" [
	is? mold msvc/target-props %agg "DynamicLibrary" mold [%agg ""]
]
--test-- "msvc: application with dots untouched" [
	is? mold msvc/target-props %r3-3.19.0 "Application" mold [%r3-3.19.0 ""]
]

;;=============================================================================
group "Moving the product (--output)"
;;=============================================================================

move-dir: join base %tmp-siskin-move/
move-test: func [
	"Moves a test file; true when it ends up at the expected place"
	dst [file!] expected [file!] /local src res
][
	if exists? move-dir [delete-dir move-dir]
	make-dir move-dir
	write src: move-dir/agg.rebx "x"
	res: siskin/move-file src join move-dir dst
	expected: join move-dir expected
	all [
		true = is? res expected
		true = is? exists? expected 'file
		true = is? exists? src none
	]
]
--test-- "move-file creates a missing dir"         [move-test %build/       %build/agg.rebx]
--test-- "move-file creates missing nested dirs"   [move-test %a/b/         %a/b/agg.rebx]
--test-- "move-file creates a dir of a named file" [move-test %out/new.rebx %out/new.rebx]
--test-- "move-file without a slash is a file"     [move-test %new          %new]
try [delete-dir move-dir]

summary
