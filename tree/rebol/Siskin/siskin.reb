Rebol [
	Title:  "Siskin Builder - core"
	Type:    module
	Name:    siskin
	Version: 0.23.7   ;; keep in sync with `siskin-version` below!
	Author: "Oldes"
	
	exports: [
		windows?
		macOS?
		linux?
		openbsd?
		freebsd?
		dragonflybsd?
		netbsd?
		posix?
		haiku?
		turris?
		bsd?
		host-windows?
		host-macOS?
		expand-env
	]
]
siskin-version: 0.23.7
;? system
banner: does [next rejoin [{
^[[0;33m═╗
^[[0;33m ║^[[1;31m    .-.
^[[0;33m ║^[[1;31m   /'v'\   ^[[0;33mSISKIN Builder } siskin-version { Rebol } rebol/version " (" rebol/platform {)
^[[0;33m ║^[[1;31m  (/^[[0;31muOu^[[1;31m\)  ^[[0;33mhttps://github.com/Siskin-framework/Builder/
^[[0;33m ╚════^[[1;31m"^[[0;33m═^[[1;31m"^[[0;33m═══════════════════════════════════════════════════════════════════════^[[m}]]

       import 'prebol
msvc:  import 'msvc
xcode: import 'xcode
mmake: import 'mmake
 msvc/siskin:
xcode/siskin:
mmake/siskin:  self

debug?: off

;--- backwards compatibility ---
if system/version < 3.17.2 [
	;; The code is using the new QUERY, so let's make it backward compatible, when needed...
	lib/query: query: function/with [
		"Forward compatibitity version!"
		target [port! file! url! block! vector! date! handle! word!]
    	field [word! block! none! datatype!] ;;"NONE will return valid modes for target type"
    	/mode ;; deprecated
	][
		mode: true
		case [
			datatype? field [mode: none]
			block? field [
				parse field [any [change set w: word! (
					all [field = 'modified file? target w: 'date]
					to set-word! :w
				) | skip]]
			]
			all [field = 'modified file? target] [field: 'date]
		]
		query*/:mode target field
	][
		query*: :lib/query
	]
]
;-------------------------------

append system/options/log [siskin: 1]

all-options: [
    #"c" "--clean"    -      "Remove cached results before build"
    #"d" "--debug"    -      "Maximum verbosity and debug messages"
    #"h" "--help"     -      "Display available options"
    #"o" "--output"   "path" "Destination path to use instead of the default one"
    #"q" "--quiet"    -      "Minimum output"
    #"l" "--list"     -      "List all possible targets (eggs) in the nest"
    #"r" "--run"      -      "Execute build product immediately"
    #"t" "--test"     -      "Soft run without real evaluation"
    #"u" "--update"   -      "Update all linked source repositories before build"
    #"v" "--verbose"  -      "Make the operation more talkative"
    #"V" "--version"  -      "Show version number and quit"
	  -  "--msvc"     -      "Create Visual Studio project and use it for a build"
	  -  "--xcode"    -      "Create XCode project and use it for a build"
	  -  "--make"     -      "Create makefile and use it for a build"
	  -  "--git-ssh"  -      "Clone gits using password-protected SSH key"
	  -  "--no-upx"   -      "Ignore default project's UPX compression setting"
	  -  "--coverage" -      "Build with gcov code coverage (gcc/clang; no strip, no UPX)"
	  -  "--gcov"     -      "Make coverage reports in coverage/<name>/ (no build)"
	  -  "--sanitize" -      "Build with AddressSanitizer (gcc/clang, when supported)"
	  -  "--script"   "path" "Evaluate Rebol script"
	  -  "--gzip"     -      "Compress the result with GZIP"
	  -  "--no-comp"  -      "Don't invoke compilation/linking step"
	  -  "--platform" "name" "Override system/platform value"
	  -  "--arch"     "arch" "Override system/build/arch value"
	  -  "--cc"       "name" "Override compiler, name or path (also SISKIN_CC)"
	  -  "--cflags"   "flags" "Additional compiler flags (also SISKIN_CFLAGS)"
	  -  "--lflags"   "flags" "Additional linker flags (also SISKIN_LFLAGS)"
	  -  "--cppflags" "flags" "Additional C++ only compiler flags (also SISKIN_CPPFLAGS)"
	  -  "--define"   "def"   "Additional preprocessor define (also SISKIN_DEFINES)"
	  -  "--undefine" "name"  "Remove preprocessor define (also SISKIN_UNDEFINES)"
]

; mapping of commands used in the interactive input into command line arguments
; it is generated in the `init-options` call
supported-commands: make block! 20
; also these 2 help strings are generated bellow
help-options-int: 
help-options-cli: none

init-options: func[/local long short hlp1 hlp2][
	hlp1: make string! 1000 ; CLI help version
	hlp2: make string! 1000 ; Interactive help version
	; Interactive version does not require `nest-name`
	; and don't use `-` and `--` before option names
	append hlp1 ajoin [
		" ^[[33mUsage: ^[[1;32m"
		second split-path system/options/boot
		either system/product = 'Siskin [""][" siskin.r3 "]
		" ^[[1;33m<nest-name> ^[[0;33m[options...] [targets...]^[[m^/"
		"^/ Possible options:^/"
	]
	append hlp2 ajoin [
		" ^[[33mUsage: ^[[0;33m[options...] [targets...]^[[m^/"
		"^/ Possible options:^/"
	]

	foreach [short long arg doc] all-options [
		long:  to word! skip long 2
		short: to word! short
		either short = '- [
			append hlp1 "^/      --"
			append hlp2 "^/      "
		][
			append hlp1 ajoin ["^/  -" short ", --"]
			append hlp2 ajoin ["^/   " short ", "]
			repend supported-commands [short long]
		]
		repend supported-commands [long long]
		long: form long
		if arg <> '- [append append long SP arg]
		append hlp1 pad long 15
		append hlp1 as-green doc
		append hlp2 pad long 13
		append hlp2 as-green doc
	]
	supported-commands: to map! supported-commands
	help-options-cli: append hlp1 lf
	help-options-int: append hlp2 lf
]

prepare-interactive: func[args [string!]][
	; preprocess user input when runing as a Rebol script or from `ask` input
	try/with [args: load args][
		print-error ["Invalid command:" as-red args]
		return none
	]
	unless block? args [args: to block! args] ; in case that input was a single value
	forall args [
		change args any [select/case supported-commands args/1  to string! args/1]
	]
	args
] 



;- environment -

nest-context: object [
	root-dir: none
	template: make map! reduce/only [ ;@@ the reduce/only is required when the source is embedded in exe!
		name:       none
		compiler:   none
		arch:       none
		root:       none
		temp:       none
		sign:       none
		output:     none ;%bin/
		bundle:     none
		source:     %""
		script:     none
		objects:    none
		gits:       []
		files:      []
		clean:      []
		assembly:   []
		libraries:  []
		shared:     []
		frameworks: []
		defines:    []
		includes:   []
		resource:   none
		entitlements: none
		rflags:     ""   ; resource options
		cflags:     ""
		cppflags:   ""
		lflags:     ""
		stack-size: none
		cc:         none
		ccpp:       none
		pre-build:  []   ; native commands executed before building (in msvc PreBuildEvent)
		post-build: []   ; not used yet
		actions:    []
		eggs:       []
	]

	nest-root:    none
	nest-spec:    none
	nest-file:    none
	nest-time:    none
	rebuild?:     false ; if force compilation of all files (even if not modified)
	no-eval?:     false
	no-upx?:      false
	coverage?:    false
	gcov?:        false
	sanitize?:    false ;; from `--sanitize` (per command batch)
	clang?:       false
	no-comp?:     false
	run-result?:  false
	update?:      false
	gzip?:        false
	CI?:          false
	target-names: copy []
	interactive?: false
	git-ssh?:     false
	git-update?:  false
	git-updates:  copy [] ; keeps what gits were updated in one commands batch
	result-code:  0     ; last returned result from eval-cmd 

	force-compiler: none

	android-sdk:  none
	android-ndk:  none

	timestamp:    none
	result:       none
	out-file:     none
	out-file-override: none
	platform-override: none
	arch-override: none
	cli-cc:       none     ;; from `--cc`
	cli-cflags:   copy ""  ;; collected from `--cflags` (per command batch)
	cli-lflags:   copy ""  ;; collected from `--lflags`
	cli-cppflags: copy ""  ;; collected from `--cppflags`
	cli-defines:  copy []  ;; collected from `--define`
	cli-undefines: copy [] ;; collected from `--undefine`
	app-file:     none ;; bundle output

	defaults: context [
		output:  %build/
		temp:    %tmp/
		debug?:  false
		verbose: 1
	]

	s: p: val: valid: none
]

dirs-stack: copy []
chars_alpha:   charset [#"a" - #"z" #"A" - #"Z"]
chars_numbers: charset [#"0" - #"9"]
chars-file:    charset [#"a" - #"z" #"A" - #"Z" #"0" - #"9" #"-" #"_" ] ;#"."

cpp-extensions: [%.cc %.cpp %.cxx %.c++]

throw-unknown-option: func[op][
	print banner
	print-error ["Unknown option:" as-red op]
	prin  newline
	print help-options-cli
	quit/return 1
]

do-args: closure/with [
	"Main Sisking input processor"
][
	init-options
	system/options/quiet: false
	extend system 'real-platform system/platform
	unprotect 'system/platform
	;? system/options
	;	? system/script/args
	;	? system/options/args
	args: system/options/args

	if string? args [ args: prepare-interactive args ]

	if all [args "--script" = first args] [
		set [script: args:] take-script-args args
		print-debug ["Executing script:" as-red to-local-file script]
		print-debug ["..with arguments:" as-red mold args]
		system/options/quiet: true
		try/with [ run-script script args ][
			print-error system/state/last-error
			quit/return 1 ;@@ TODO: choose which error number to use
		]
		quit
	]
	
	if args [
		; expand short options
		forall args [
			if string? args/1 [
				parse args/1 [
					"--" to end (
						unless pos: find all-options args/1 [
							throw-unknown-option args/1
						]
						;; skip the option's value (may start with `-`)
						if pos/2 <> '- [args: next args]
					)
					|
					#"-" copy ops: to end (
						new: clear []
						skip-val?: false
						forall ops [
							either pos: find/case all-options ops/1 [
								append new copy pos/2
								skip-val?: pos/3 <> '-
							][
								throw-unknown-option args/1
							]
						]
						change/part args new 1
						if skip-val? [args: next args]
					)
				]
			]
		]
		; check for early options...
		case/all [
			find args "--debug"   [ defaults/debug?: debug?: on defaults/verbose: 4]
			find args "--quiet"   [ system/options/quiet: on ]
			find args "--version" [ print banner quit ]
			find args "--help"    [ print banner print help-options-cli quit]
			find args "--git-ssh" [ git-ssh?: on]
			find args "--update"  [ git-update?: on]
			find args "--no-comp" [ no-comp?: on]
			platform-override: select args "--platform" [
				try/with [
					system/platform: to word! platform-override
					print-info ["System platform changed to:" as-green system/platform]
				][
					print system/state/last-error
					platform-override: none
				]
				remove/part find args "--platform" 2
			]
			arch-override: select args "--arch" [
				try/with [
					unprotect in system/build 'arch
					system/build/arch: arch-override: to word! arch-override
					print-info ["Target architecture changed to:" as-green system/build/arch]
				][
					print system/state/last-error
					arch-override: none
				]
				remove/part find args "--arch" 2
			]
		]
	]

	unless system/options/quiet [print banner]

	;- (temp hack): allow identify real platform
	if system/real-platform = 'Linux [
		tmp: copy ""
		call/shell/output/wait "uname -s" tmp
		print-info ["System uname:" as-green trim/tail tmp]
		if not platform-override [
			tmp: to word! trim/all tmp
			if find [OpenBSD FreeBSD] tmp [
				system/platform: tmp
				print-info ["System platform changed to:" as-green tmp]
			]
		]
	]
	
	change-dir root-dir: system/options/path
	unless get-env 'SISKIN_INSTALL [ add-env 'SISKIN_INSTALL root-dir/install ]
	either tmp: get-env 'SISKIN_TEMP [
		;; set by the user: used as the temp dir for nests without `temp:`
		;; (relative paths are resolved against the start dir)
		defaults/temp: to-abs-dir tmp
	][	add-env 'SISKIN_TEMP root-dir/temp ]
	;; `--arch` always wins; otherwise keep a user-set SISKIN_ARCH
	if any [arch-override not get-env 'SISKIN_ARCH] [
		add-env 'SISKIN_ARCH form system/build/arch
	]

	if debug? [?? args]
	if all [string? args empty? args][args: none]
	either all [args not empty? args][
		unless block? args [args: reduce [args]]
		project: to-rebol-file take args
		parts: split-path project
		unless any [
			'file = exists? nest: project
			'file = exists? nest: join project %.nest
			'file = exists? nest: join project %/.nest
			'file = exists? nest: rejoin [%./ project %/ parts/2 %.nest ]
			'file = exists? nest: rejoin [%./tree/ project %.nest]
			'file = exists? nest: rejoin [%./tree/ project %/ parts/2 %.nest]
			'file = exists? nest: rejoin [%./projects/ project %.nest]
			'file = exists? nest: rejoin [%./projects/ project %/ parts/2 %.nest]
		][
			print-error ["Nest not found:" as-red project]
			exit
		]

		;?? nest
		try/with [ do-nest nest args ][ print-error none ]
	][
		; Script may be evaluated from inside Siskin utility or as a Rebol script! 
		print help-options-cli
		exit
	]
] :nest-context

do-strip: closure/with [spec [map!] file [file!]][
	;-- strip resulted binary
	if debug? [
		print-error "STRIP ignored in the debug build!"
		exit
	]
	any [
		all [file? spec/strip       exists? strip: spec/strip]
		all [spec/compiler = 'clang exists? strip: locate-tool 'llvm-strip none]
		strip: locate-tool 'strip none
	]
	either exists? strip [
		print-info ["Stripping binary from:" as-yellow size? file as-cyan "bytes"]
		eval-cmd/no-quit/v [to-local-file strip file either host-macOS? [""]["-s "]]
	][
		print-error "STRIP command not found!"
	]
] :nest-context

do-upx: closure/with [file [file!]][
	if any [no-upx? debug?] [
		print-info "UPX compression skipped!"
		exit
	]
	upx: locate-tool 'upx none
	unless any [
		exists? upx
		exists? expand-env copy upx
	][
		print-error "UPX command not found!"
		unless host-windows? [exit]
		try/with [
			print-info "Downloading UPX"
			bin: read https://github.com/upx/upx/releases/download/v5.2.0/upx-5.2.0-win32.zip
			if #{28275e48a8b5ff9719c98a3d6ce68cb4437721f599ca2d904e8f4026a0a0558b} <> checksum bin 'sha256 [
				print-error "UPX binary checksum failed!"
				exit
			]
			exe: codecs/zip/decode/only bin [%upx-5.2.0-win32/upx.exe]
			upx: write root-dir/upx.exe exe/2/2
			add-env-path root-dir
		] [	print-error system/state/last-error exit ]
	]

	either any [
		exists? upx
		exists? expand-env copy upx
	][
		set-env "UPX" none ; upx tool is using it for some unknown reason and don't like our use
		eval-cmd/no-quit/vv [upx file]
	][
		print-error ["UPX command not found! (" mold upx ")"]
	]
] :nest-context

gzip-file: closure/with [file [file!]][
	print-info ["Compress file:" file]
	bin: read/binary file
	bin: compress/level bin 'gzip 9
	out-file: write/binary join file %.gz bin
] :nest-context

do-rebol2: closure/with [code [string! file!]][
	add-env-path root-dir
	rebol2: any [
		get-env "REBOL2"
		locate-tool 'rebol2 none
	]
	if 'file <> exists? rebol2 [
		print-error "REBOL2 not found!"
		switch system/real-platform [
			windows [
				url: http://www.rebol.com/downloads/v278/rebol-view-278-3-1.exe
				crc: #{1DEF65DDE53AB24C122DA6C76646A36D7D910790}
			]
			linux [
				url: http://www.rebol.com/downloads/v278/rebol-view-278-4-3.tar.gz
				crc: #{F078EF80744DF217AAB5CD60E75B5A5D2690F396}
			]
			macos
			Macintosh [
				url: http://www.rebol.com/downloads/v278/rebol-view-278-2-5.tar.gz
				crc: #{E45DEFC8155D157090588F85B521A40FA7A30E48}
			]
		]
		unless url [
			print-error ["REBOL2 not available for" system/real-platform "platform!"]
			exit
		]
		try/with [
			print-info "Downloading REBOL2"
			bin: read/binary url
			if crc <> checksum bin 'sha1 [
				print-error "REBOL2 binary checksum failed!"
				exit
			]
			either host-windows? [
				rebol2: write root-dir/rebol2.exe bin
			][
				; file is *.tar.gz
				tar: decode 'tar decompress bin 'gzip
				rebol2: write root-dir/rebol2 tar/6/1
				eval-cmd/v ["chmod +x" root-dir/rebol2]
			]
			add-env "REBOL2" to-local-file rebol2
		] [	print-error system/state/last-error exit ]
	]
	;It looks that Rebol2 does not support output redirection, so use temp file...
	eval-cmd/log/v [rebol2 "-csw" trim/lines code] %log.txt

] :nest-context

add-pre-build: func[dest cmd [block!]][
	cmd: new-line/all reduce cmd false
	append dest/pre-build new-line cmd true
]

next-pre-build-cmd: func [
;	"Returns the position of the next pre-build command (each one starts on a new line)"
	pos [block!]
][
	pos: next pos
	while [all [not tail? pos  not new-line? pos]][pos: next pos]
	pos
]

warn-do-code: func [
;	"Warns that inline `do [code]` can't run in a generated project; returns the message"
	code [block!]
	/local msg
][
	msg: reform [
		"`do [code]` is not supported in generated projects (use `do %file`):"
		mold/flat/part code 40
	]
	print-warn msg
	msg
]

add-action: func[
	dest
	name [set-word!]
	spec [block!]
	code [block!]
	/local title
][
	parse spec [
		opt set title string!
		;TODO: args
	]
	append/only append dest/actions name compose/only [
		title: (title)
		code: (preprocess code)
	]
]

parse-nest: closure/with [
	nest [file! block!]
	dest [map! block! none!]
][
	;if file? nest [print-info ["Parsing nest:" as-green nest]]
	if file? nest [
		nest-time: modified? nest
	]
	spec: preprocess nest

	case [
		block? dest [dest: to map! dest]
		none?  dest [dest: copy/deep template]
	]
	if arch-override [dest/arch: arch-override]

	src-dir: any [dest/source %""]
	truthy: ['true  | 'on  | quote 1]
	falsy:  ['false | 'off | 'none | quote 0]

	reserved-words: [
		ar arch assembly cc cflags cppflags clean compiler define defines file files
		flags git github include includes lflags libraries library libs
		name needs optimize out-dir output shared source stack-size strip
		eggs temp temp-dir tools upx framework frameworks info entitlements
	]

	get-spec-block-value: func[spec [map!] what /local block][
		unless block: spec/:what [block: spec/:what: copy []]
		unless block? block [
			print-error [
				"Unexpected type of:" as-red form what
				as-purple "Expected block, but have got:" as-red type? block
			]
			return none
		]
		block
	]

	add-files: func[spec [map!] what [word!] files /local block file][
		files: either block? files [preprocess files][to block! files]
		unless block: get-spec-block-value spec what [exit]
		forall files [
			file: files/1
			switch/default type?/word file [
				file! [
					if rel-path? file [file: join src-dir file]
					append block clean-path file
				]
				get-word! [
					add-files spec what any [
						select dest file
						select nest-spec file
					]
				]
			][
				print-warn ["Unexpected file input:" as-red mold file]
			]
		]
	]
	add-to: func[spec [map!] what [word!] values /local block][
		values: either block? values [preprocess values][to block! values]
		unless block: get-spec-block-value spec what [exit]
		forall values [
			switch/default type?/word values/1 [
				word! string! ref! [
					append block values/1
				]
				get-word! [
					add-to spec what any [
						select dest values/1
						select nest-spec values/1
					]
				]
			][
				print-warn ["Unexpected `add-to` input:" as-red mold values/1]
			]
		]
	]

	opt-get-word: [opt [p: get-word! (
		change/only p select dest first p
	) :p]]

	logic: [
		       set val: logic!
		| truthy ( val: true  )
		| falsy  ( val: false )
	]

	parse copy spec [any [
		;x: (probe first x)
		  quote name:       set val:  any-string!      ( dest/name: to string! val )
		| quote tools:      set val:  any-string!      ( tools: expand-env val ) ; stored in nest-context!
		| quote git:        set val: [url! | block!]   ( append dest/gits val )
		  opt [set val: [refinement! | tuple!] (append dest/gits val)] ;optional branch
		| quote github:     set val: [path! | file! | ref!] (
			if ref? val [val: join %Siskin-framework/ val]
			append dest/gits either all [git-ssh? not CI? ][
				as url! join "git@github.com:" [val %.git]
			][	join https://github.com/ [val %.git] ]
		) opt [set val: [refinement! | tuple!] (append dest/gits val)] ;optional branch
		| quote eggs: [opt 'only (clear dest/eggs) ] set val: block! (
			append dest/eggs preprocess val
		)
		| quote stack-size: set val:  integer!            ( dest/stack-size: val )
		| quote arch:       set val:  word!               ( dest/arch: any [arch-override val] )
		| quote root:       set val:  file!               ( dest/root: clean-path val )
		| quote sign:      [set val: string! | logic]     ( dest/sign:       val )
		| quote bundle:     set val:  block!              (
			either block? dest/bundle [
				append dest/bundle val
			][
				dest/bundle: val
			]
		)
		|[quote temp-dir: | quote temp:  ] set val: file! ( dest/temp:   dirize expand-env val )
		|[quote out-dir:  | quote output:] set val: file! ( dest/output: dirize expand-env val )
		|[quote compiler: | quote cc:    ] [
			  set val: any-string! ( dest/cc: expand-env to-rebol-file val )
			| falsy                ( dest/compiler: none)
			| set val: word!       ( dest/compiler: val)
		]
		| quote ar: set val: any-string! ( dest/ar: expand-env to-rebol-file val )
		| quote strip: [
			  set val: any-string! ( dest/strip: to file! val )
			| logic                ( dest/strip: val )
		]
		| quote upx: [
			  set val: any-string! ( dest/upx: to file! val )
			| logic                ( dest/upx: val )
		]
		| quote source: set val: any-string! ( 
			src-dir: to file! val
			if not empty? src-dir [
				src-dir: dirize expand-env copy src-dir
			]
			dest/source: src-dir
		)
		|[quote includes: | quote include:] set val: [any-string! | block!] (
			if none? dest/includes [ clear dest/includes ]
			if not block? val [val: reduce [val]]
			append dest/includes val
		)

		|[quote files: | quote file:][
			['none | none!] ( clear dest/files )
			|
			opt ['only (clear dest/files )]
			opt-get-word
			set val: [block! | file!] ( add-files dest 'files val )
		]
		|[quote needs: | 'needs] set val: [word! | block!] ( unless prep-needs/required val dest/arch [return false] )
		|[quote clean: | 'clean] [
			'none ( clear dest/clean )
			|
			opt ['only (clear dest/clean )]
			opt-get-word
			set val: [block! | file!] ( add-files dest 'clean val )
		]
		| quote shared: set val: [file! | block!] ( append dest/shared val )
		| quote assembly: 
			opt ['only (clear dest/assembly)]
			[ set val: file!  (append dest/assembly join src-dir val)
			| set val: block! (foreach file val [append dest/assembly join src-dir val])
			]
		|[quote flags: | quote cflags: | quote flag:]
			opt ['only (
				clear dest/cflags
				clear dest/lflags
			)] set val: [block! | word! | string!] (
				val: either block? val [preprocess val][to block! val]
				forall val [ add-flag dest val/1 ]
			)
		|[quote lflags: | quote lflag:] any [
			['only | 'none]       (clear dest/lflags)
			| set val: any-string! (append-flag dest/lflags val)
			| p: block! :p into [
				some [
					set val: 1 skip (
						val: form val
						append-flag dest/lflags val
					)
				]
			]
		]
		|[quote cppflags: | quote cppflag:] any [
			['only | 'none]       (clear dest/cppflags)
			| set val: any-string! (append-flag dest/cppflags val)
			| p: block! :p into [
				some [
					set val: 1 skip (
						val: form val
						append-flag dest/cppflags val
					)
				]
			]
		]
		|[quote rflags: | quote resource-options:] any [
			['only | 'none]       (clear dest/rflags)
			| set val: any-string! (append-flag dest/rflags val)
			| p: block! :p into [
				some [
					set val: 1 skip (
						val: form val
						append-flag dest/rflags val
					)
				]
			]
		]
		| quote flags: 'none ( clear dest/cflags clear dest/lflags )
		| quote optimize: set val [integer! | 'size | 'z | 's | 'fast] (
			add-flag dest join #"O" case [
				val = 'size [#"s"]
				true        [val ] 
			]
		)
		|[quote define:  | quote defines:][
			'none (clear dest/defines)
			|
			opt ['only (clear dest/defines  )]
			opt-get-word
			set val: [word! | string! | ref! | block!] (add-to dest 'defines val)
		]
		| quote entitlements: set val file! (
			if rel-path? val [val: join what-dir val]
			dest/entitlements: val
		)

		|[quote library: | quote libraries: | quote libs:] 
			opt ['only (clear dest/libraries)]
			set val: [file! | block!] (append dest/libraries val)

		|[quote framework: | quote frameworks:] 
			opt ['only (clear dest/frameworks)]
			set val: [word! | file! | block!] (append dest/frameworks val)

		|['set | 'set-env] set var: [any-string! | any-word!] set val: [string! | file! | block!] (
			if block? val [val: ajoin/with val SP]
			try [val: expand-env copy val]
			;; When file, then expand it, convert to full path and to OS syntax.
			if file? val [try [val: to-local-file to-real-file val]]
			add-env var val
		)

		| pos: set name: set-word! [
			'action set spec: block! set code: block!(
				add-action dest name spec code 
			)
			; any `key: value` quote stored and can be used by `get-word!`
			|
			opt-get-word
			set val: 1 skip (
				;quit
				if find reserved-words to word! name [
					print-error rejoin [
						"Invalid dialect use at: ^[[31m"
						next mold/flat/part pos 50
					]
					return false
				]
				if block? val [val: preprocess val]
				case [
					all [val block? dest/:name] [
						append dest/:name val
					]
					'else [
						dest/(name): val
					]
				]
			)
		]
		| set name: get-word! pos: (
			either val: dest/:name [
				if block? val [val: preprocess val]
				insert pos val
			][
				print-error rejoin ["Failed to process:" as-red mold name]
				return false
			]
		)
		|
		'info set val: string! (
			print-info val
		)
		|
		'fail set val: string! (
			print-error val
			return false
		)
		|
		'pushd set val: file! (
			add-pre-build dest ['pushd val]
		)
		|
		'popd (
			add-pre-build dest ['popd]
		)
		|
		'python set val: file! (
			add-pre-build dest ['python val]
		)
		|
		'msbuild set val: file! set args: string! (
			add-pre-build dest ['msbuild val args]
		)
		|
		'cmd set dir: opt file! set val: [string! | block!] (
			if block? val [val: form val]
			add-pre-build dest ['cmd dir val]
		)
		|
		'call set val: [file! | string!]  (
			add-pre-build dest ['call val]
		)
		|
		'Rebol2 set val: string! (
			add-pre-build dest ['Rebol2 val]
		)
		|
		'Rebol3 set val: string! (
			add-pre-build dest ['Rebol3 val]
		)
		|
		'Red set val: file! (
			add-pre-build dest ['Red val]
		)
		|
		'do [
			set val: file! set args: opt [string! | block! | none! | none] (
				add-pre-build dest ['do val args]
			)
			|
			set val: block! (
				add-pre-build dest ['do val]
			)
		]
		|
		'preprocess set val: file! set args: opt [file! | none! | none] (
			add-pre-build dest ['preprocess val args]
		)
		|
		set val: word! (
			either find dest/actions val [
				add-pre-build dest ['action val]
			][
				print-error ["Unknown action: " mold val]
				return false
			]
		)
		|
		pos: 1 skip (
			print-error rejoin [
				"Invalid dialect use at: ^[[31m"
				next mold/flat/part pos 50
			]
			return false
		)
	]]

	; Disable compiler assignment when "--no-comp" option is used
	if no-comp? [dest/compiler: none]

	dest/files: unique dest/files
	new-line/all dest/files true

;	;add these flag even when not specified by user as these are needed
;	unless dest/arch [
;		?? dest/arch
;		dest/arch: any [
;			select system/build 'arch
;			select system/build 'target
;			either find form system/build/os "-x64" ['x64]['x86] ;@@ deprecated!
;		]
;	]
;	switch dest/arch [
;		x86 [ add-flag dest 'm32 ]
;		x64 [ add-flag dest 'm64 ]  
;	]
;? dest
	dest
] :nest-context

print-eggs: function [nest-spec][
	i: w: 0
	print as-yellow "^/Found eggs:"
	target-names: clear []
	;; first collect (to find max width)..
	parse nest-spec/eggs [
		any [
			set name: string! set target: block! (
				i: i + 1
				w: max w length? id: form select target 'name 
				repend target-names [i id name]
			)
			| p: 1 skip (
				print-error ["Unknown target rule at:" as-red mold p]
			) 
		]
	]
	;; then print...
	foreach [i id name] target-names [
		ind: append/dup clear "" #"-" w - length? id
		print ajoin [
			as-yellow pad/left i 3
			": " as-green id SP
			as-gray ind
			as-gray "> "
			name
		]
	]
]

parse-action: closure/with [
	nest [file! block!]
	dest [map! block! none!]
][
	if file? nest [print-info ["Parsing nest:" as-green nest]]
	spec: preprocess nest
] :nest-context

do-nest: closure/with/extern [
	nest [file!]
	args [block!]
	/with parent [map!]
][
	CI?: ("true" = get-env "CI")
	supported-commands/q: 'quit ; changed shortcut for use in the interactive mode

	nest-file: any [to-real-file nest nest]
	forever [
		debug?: defaults/debug?
		add-env 'SISKIN_OPTION_DEBUG either debug? ["ON"]["OFF"]
		if any [
			none? nest-time
			none? nest-file
			parent
			all [
				date? tmp: query nest-file 'modified
				nest-time < tmp
			]
		][

			if nest [print-info ["Processing nest:" as-green to-local-file clean-path nest]]

			unless interactive?: empty? args [
				print-info ["With commands:" as-green mold args]
			]
			nest-time: tmp
			set [nest-root: nest:] split-path nest-file
			nest-root: pushd nest-root
			nest-spec: parse-nest nest none
			unless nest-spec [exit]

			if parent [
				foreach [k v] parent [
					if any [none? v all [series? v empty? v]] [continue]
					;print ["extending:" mold k mold v]
					extend nest-spec k v
				]
				;not empty? parent/eggs] [
				;;@@ using so far just eggs
				;nest-spec/eggs: parent/eggs
			]

			if debug? [?? nest-spec]
			any[
				all [any-string? nest-spec/root 'dir = exists? nest-root: clean-path nest-spec/root]
				nest-root: clean-path first split-path nest
			]
			add-env "NEST_ROOT" nest-root
			pushd make-dir/deep nest-root

			clone-gits nest-spec/gits

			eggs: nest-spec/eggs
			if file? nest: nest-spec/nest [
				; nest has a link to another nest
				try/with [
					nest-spec/gits: none
					nest-spec/nest: none
					do-nest/with nest args nest-spec
				][ print-error none ]
				exit
			]
			unless block? eggs: nest-spec/eggs [ exit ]

			if debug? [??  eggs]
		]

		try/with [
			clear git-updates
			git-update?: false
			if any [none? args all [block? args empty? args not CI?]][
				;-- Interactive mode -------------------------
				if empty? nest-spec/eggs [
					sys/log/error 'SISKIN "No eggs in this nest!"
					quit
				] 
				unless none? args [print-eggs nest-spec]
				args: ask as-green "^/Egg command: "
				unless args [ quit ] ; CTRL+C
				args: prepare-interactive args
				;? args
				unless args [ continue ] ; in case of error
			]

			; make sure, that args are block even for a not interactive input
			; (may be string when running Builder as a pure Rebol script with just a single argument)
			unless block? args [args: reduce [args]]

			if empty? args [ continue ]

			; convert string arguments into options, integers or files
			forall args [
				unless string? args/1 [continue]
				parse args/1 [
					"--" to end (
						if find all-options args/1 [
							args/1: to word! remove/part args/1 2
						]
					)
					| #"%" to end (
						if file? tmp: try [load args/1][ change args tmp ]
					)
					| some chars_numbers end (change args to integer! args/1)
					;| (change args to string! args/1)
				]
			]

			if debug? [?? args]

			no-eval?: false
			run-result?: false
			set-env "NEST_SPEC" none

			system/options/log/siskin: defaults/verbose

			options: [
				  'test    (no-eval?: true) ;-- like normal build command, but there are no evaluations
				| 'clean   (rebuild?: true) ;@@ TODO: could be better used to delete all cache files
				| 'v       (system/options/log/siskin: 1)
				| 'vv      (system/options/log/siskin: 2)
				| 'vvv     (system/options/log/siskin: 3)
				| 'vvvv    (system/options/log/siskin: 4)
				| 'verbose (system/options/log/siskin: system/options/log/siskin + 1)
				| 'debug   (system/options/log/siskin: 4 debug?: on)
				| 'quiet   (system/options/log/siskin: 0 debug?: off)
				| 'run     (run-result?: on)
				| 'msvc    (force-compiler: @msvc)
				| 'xcode   (force-compiler: @xcode)
				| 'make    (force-compiler: @make)
				| 'update  (git-update?: on)
				| 'git-ssh (git-ssh?: on)
				| 'no-upx  (no-upx?: on)
				| 'coverage (coverage?: on)
				| 'gcov     (gcov?: on)
				| 'sanitize (sanitize?: on)
				| 'gzip    (gzip?: on)
				| 'cc      set val: string! (cli-cc: val)
				| 'cflags  set val: string! (append append cli-cflags val SP)
				| 'lflags  set val: string! (append append cli-lflags val SP)
				| 'cppflags set val: string! (append append cli-cppflags val SP)
				| 'define  set val: string! (append cli-defines val)
				| 'undefine set val: string! (append cli-undefines val)
				| 'output  set out-file-override: skip (
					out-file-override: to-rebol-file out-file-override
					unless abs-path? out-file-override [
						insert out-file-override root-dir
					]
				)
			]
			;? args
			parse args [
				any [
					(
						;-- reset states if there are more commands in one call
						;@@ TODO: may need more additions!
						rebuild?:    false
						clang?:      false
						run-result?: false
						git-update?: false
						git-ssh?:    false
						force-compiler: none
						out-file-override: none
						cli-cc: none
						clear cli-cflags
						clear cli-lflags
						clear cli-cppflags
						clear cli-defines
						clear cli-undefines
						coverage?: false
						gcov?: false
						sanitize?: false
						result-code: 0
					)

					any options
					copy ids: some [integer! | file! | string!]
					(
						if all [
							out-file-override
							1 < length? ids
							not dir? to-rebol-file out-file-override
						][
							print-error "Using output override for multiple targets!"
							break
						]
						forall ids [
							out-file: none
							unless build-target ids/1 [break]
							if all [
								run-result?
								not no-eval?
								block? result
								file? result/name
							][
								print [as-green "^/Executing:" to-local-file result/name]
								either find [%.reb %.r3 %.r] suffix? result/name [
									;; result is a Rebol script!
									;launch/wait result/name
									print-warn "Running Rebol scripts is not available from the Builder!"
								][
									pushd first split-path result/name
									eval-cmd/no-quit/v to-local-file result/name
									popd
								]
							]
						]
					)
					| 'list    (print-eggs nest-spec)
					| 'version (print banner)           break
					| 'help    (print help-options-int) break
					| some options ; these options are for building, but they should not be listed as unknown
					  opt [end (if rebuild? [print-error "The clean option requires some target!"])]
					| ['q | 'quit] (interactive?: false)
					| p: 1 skip (print-error ["Unknown command:" as-red mold first p])
				]
			]
			args: none
		] :on-error-warn
		
		unless interactive? [break]
	]
	popd
] :nest-context [debug?]


get-spec: closure/with [
	command [integer! file! string!]
][
	n: 1
	foreach [name spec] nest-spec/eggs [
	;?? name ?? spec
		if any [
			command = n
			command = name
			command = select spec 'name
		][
			unless system/options/quiet [print [as-green "^/Building:" as-red name]]
			return parse-nest spec copy/deep nest-spec
		]
		++ n
	]
	none
] :nest-context


get-git-dir: func[
	"Returns local directory name of a git repository"
	git [url! file!]
	/local dir pos
][
	dir: second split-path git
	if pos: find/last/match dir %.git [clear pos]
	dir
]

update-git: function/with [
	git [file!]
][
	git: to-real-file git
	if find git-updates git [exit]
	unless system/options/quiet [print [as-green "Updating GIT:" to-local-file git]]
	append git-updates git ;; stores this git not to be updated multiple time in one command batch
	try/with [
		pushd git
		eval-cmd/vv {git pull}
		popd
	] :on-error-throw
] :nest-context

update-gits: function/with [
	spec [map!]
][
	foreach git spec/gits [
		;; gits may be followed by an optional branch (refinement! or tuple!)
		if any [url? git file? git] [update-git get-git-dir git]
	]
] :nest-context

build-target: closure/with [
	command [block! integer! file! string!]
][
	timestamp: now/time/precise
	try/with [
		unless spec: get-spec command [
			;; get-spec returns none when no egg matches and false when the egg’s spec fails to parse
			if none? spec [
				print-error ["Command not handled:" as-red mold command]
			]
			print-failed
			return false
		]
		if git-update? [update-gits spec]
		apply-compiler-override spec
		apply-extra-flags spec
		if coverage? [apply-coverage spec]
		if gcov? [return do-gcov spec]
		if sanitize? [apply-sanitize spec]
		normalize-defines spec

		if force-compiler [
			switch force-compiler [
				@msvc  [build-msvc  spec  exit]
				@xcode [build-xcode spec  exit]
				@make  [build-make  spec  exit]
			]
		]

		try/with [build spec][
			print-error system/state/last-error
			print-failed
			return false
		]
	] :on-error-quit
	true
] :nest-context

build-msvc: function/with [
	"Build using Microsoft's Visual Studio project"
	spec [map!]
][
	try/with [
		spec/eggs: none
		bat: msvc/make-project/:debug? spec
		eval-cmd/v [bat]
		;? spec
		file: rejoin [
			any [spec/root what-dir]
			either debug? [%msvc/Debug-][%msvc/Release-]
			any [select [x64 "x64/" arm64 "ARM64/"] spec/arch "Win32/"]
			spec/name
		]
		finalize-build spec file
	] :on-error-quit
] :nest-context

build-xcode: function/with [
	"Build using Apple's XCode project"
	spec [map!]
][
	try/with [
		spec/eggs: none
		spec/compiler: 'xcode
		
		xcodeproj: xcode/make-project spec

		if debug? [
			; to get info about xcodeproj:
			eval-cmd/v ["xcodebuild -list -project " xcodeproj]
			; to see settings:
			eval-cmd/v ["xcodebuild -configuration Release -showBuildSettings -project " xcodeproj]
		]

		; to build xcodeproj:
		unless no-eval? [
			eval-cmd/v ["xcodebuild -configuration Release -project " xcodeproj " build" either debug? [""][" -quiet"]]
			finalize-build spec spec/output
		]
	] :on-error-quit
] :nest-context

build-make: function/with [
	"Build using GNU makefile"
	spec [map!]
][
	try/with [
		spec/eggs: none
		file: mmake/make-project spec
		eval-cmd/v ["make -f" file]
		finalize-build spec to file! spec/name
	] :on-error-quit
] :nest-context

build: function/with [
	"Build using given specification"
	spec [map!]
][
	foreach [k v] defaults [
		unless spec/:k [
			print-debug ["Using default" k "as" as-red v]
			spec/:k: v
		]
	]
	out-file: any [spec/exe-file spec/name spec/target]
	if out-file [
		out-file: to-rebol-file out-file
		if abs-path? out-file [
			either dir? out-file [
				spec/output: out-file
				out-file: any [spec/exe-file spec/name spec/target]
			][
				parts: split-path out-file 
				spec/output: parts/1
				out-file:    parts/2
			]
		]
	]
	spec/defines: copy new-line/all unique spec/defines true
	foreach def spec/defines [
		;?? def
		if any-string? def [expand-env def]
		;?? def
	]

	spec/includes: copy new-line/all unique spec/includes true
	foreach inc spec/includes [ expand-env inc ]

	if block? spec/libraries [
		spec/libraries: new-line/all unique spec/libraries true
	]

	while [not tail? spec/files][
		parts: split-path spec/files/1
		spec/files: either find parts/2 #"*" [
			;?? parts
			remove spec/files
			wc: wildcard parts/1 parts/2
			foreach f wc [
				append spec/files join parts/1 second split-path f
			]
			skip spec/files length? wc
		][	next spec/files ]
	]
	new-line/all spec/files: head spec/files true

	;- check existence of all files (optionaly adding extensions)
	foreach file spec/files [
		unless exists? file [
			source: get-file-with-extensions file [%.c %.cpp %.cc %.m]
			either source [
				change file source
			][
				;; Some files may be generated, so this is not necessarily an error.
				print-warn ["Source file not found:" to-local-file file]
			]
		]
	]
	foreach file spec/clean [
		unless exists? file [
			source: get-file-with-extensions file [%.c %.cpp %.cc %.m]
			change file source
		]
	]

	spec/clean: new-line/all sort intersect spec/files spec/clean true

	;src-dir: to-rebol-file preprocess-dirs any [spec/source %""]

	switch spec/arch [
		x86 x86-win32 [ add-flag spec 'm32 ]
		x64           [ add-flag spec 'm64 ]  
	]

	probe-spec spec [
		name
		files
		clean
		libraries
		shared
		defines
		includes
		stack-size
		cflags
		cppflags
		lflags
		libs
		compiler
		bundle
		entitlements
	]

	;- prepare libs & flags
	cflags: spec/cflags
	cppflags: spec/cppflags
	lflags: spec/lflags

	; stack size
	if all [
		spec/stack-size
		none? find lflags "-shared" ; don't use stack-size setting when making a shared library
	][
		case [
			windows? [
				;This does not work on Linux!
				append lflags rejoin either find form spec/compiler "gcc" [
					["-Wl,--stack="                 spec/stack-size  ]
				][	["-Wl,-stack:0x" skip to-binary spec/stack-size 4]]
			]
			OpenBSD?
			Linux? [
				;This does not work with Apple's clang!
				append lflags join "-Wl,-z,stack-size=" spec/stack-size
			]
			macOS? [
				append lflags join "-Wl,-stack_size -Wl,0x" skip to-binary spec/stack-size 4
			]
		]
		append lflags #" "
	]

	; static libraries
	if block? spec/libraries [
		libs: copy ""
		foreach lib spec/libraries [
			;lib: preprocess-dirs lib
			clear-extension lib %.lib
			append libs rejoin either find "/\" last lib [
				["-L" to-local-file lib #" "]
			][	["-l" to-local-file lib #" "]]
		]
	]

	; dynamic libraries
	dylib-fix: copy []
	shared: copy ""
	if block? spec/shared [
		; include output directory for shared libraries lookup
		insert shared ajoin ["-L" to-local-file clean-path spec/output #" "]
		foreach file spec/shared [
			;file: preprocess-dirs file
			set [dir: file:] split-path file
			if dir <> %./ [
				append shared ajoin ["-L" to-local-file clean-path dir #" "]
			]
			switch system/platform [
				Windows   [
					add-extension file either clang? [%.lib][%.dll]
				]
				macOS
				Macintosh [
					parse file [remove "lib" to end]
					clear-extension file %.dylib
					append shared ajoin ["-l" file #" "]
					continue
					
					;add-extension file %.dylib
					;if all [
					;	find file #"/"
					;	rel-path? file
					;][
					;	append dylib-fix file
					;]
				]
				Linux     [
					parse file [remove "lib" to end]
					clear-extension file %.so
					append shared ajoin ["-l" file #" "]
					continue
				]
			]
			;if rel-path? file [insert file spec/output]
			append append shared to-local-file file #" "
		]
	]

	; defines
	defines: form-define-flags spec/defines
	;append cflags defines
	;append lflags defines ;- defines may be needed in linker phase when processing assembly code!

	; frameworks
	foreach frm spec/frameworks [
		set [dir: file:] split-path to file! frm
		if dir <> %./ [
			append lflags ajoin [" -F'" clean-path dir #"'"]
		]
		clear-extension file %.framework
		append lflags ajoin [" -framework '" file #"'"]
	]

	; includes
	includes: make string! 1000
	foreach inc spec/includes [
		append append includes " -I" to-local-file inc
	]

	append cflags #" "
	append cppflags #" "
	append lflags #" "

	spec/libraries: libs
	spec/shared: shared

	if none? spec/arch [spec/arch: detect-arch cflags]

	;- prepare a directory to hold object files                                 

	if none? spec/objects [spec/objects: default-objects-dir spec out-file]
	;; counters of previous runs would be summed (or not match rebuilt objects)
	if coverage? [delete-gcda spec/objects]

	probe-spec spec [
		objects
		libraries
		shared
		cflags
		cppflags
		lflags
		arch
	]

	add-env "DEFINES" trim defines
	add-env "INCLUDES" trim includes
	add-env "NEST_SPEC" to-local-file clean-path spec/objects/spec.reb

	either empty? spec/files [
		;; ignore compiler setting if there are no files to be compiled
		spec/compiler: none
	][
		;; creates the dir only if there are any files to be compiled
		make-dir/deep spec/objects
		save spec/objects/spec.reb spec
	]

	;- preprocession phase..
	unless empty? spec/pre-build [
		print-info "Evaluate pre-build scripts.."
		eval-code spec spec/pre-build
	]

	have-files?: not all [empty? spec/files empty? spec/assembly]
	expect-build?: any [spec/script have-files?]

	unless spec/compiler [
		if have-files? [
			;; if there are any files to be compiled, warn that the compiler is unknown
			print-info "No compiler to use."
		]
		unless out-file [
			out-file: spec/script ;; if Rebol preprocessor was used 
		]
		unless out-file [
			;; if there is still no expected output...
			if have-files? [
				;; and there are files to be compiled, than the build failed!
				print-failed
			]
			;; else just exit (when target is just a pre-build script with no expected result or set of commands)
			exit
		]
		;; the output is still expected...
		unless abs-path? out-file [
			;; force the out-file to be absolute
			out-file: clean-path rejoin [spec/output out-file]
		]
		;; so check if it exists...
		finalize-build/no-fail spec out-file
		;; and exit, because there is no compilation involved
		exit
	]
	unless have-files? [
		print-info "No files to compile."
		exit
	]

	any [
		all [spec/cc any [
			exists? cc: spec/cc
			exists? cc: add-extension copy spec/cc %.exe
			exists? cc: add-extension copy spec/cc %.cmd
		]]
		cc: locate-tool spec/compiler spec/arch
	]

	if debug? [?? spec/cc ?? cc]
	unless cc [
		print-error ["Compiler not defined or found:" as-red mold spec/compiler]
		exit
	]
	
	if debug? [try [eval-cmd/vv/no-quit [cc "--version"]]]

	cc-dir: first split-path cc
	any [
		all [spec/ar any [
			exists? ar: spec/ar
			exists? ar: add-extension copy spec/ar %.exe
		]]
		all [spec/compiler = 'clang
			exists? ar: locate-tool 'llvm-ar spec/arch
		]
		exists? ar: locate-tool 'ar spec/arch

		ar: cc
	]
	if debug? [?? ar]

	;- remove objects of files which must be always compiled                    
	unless empty? spec/clean [
		print-info "Cleaning..."
		foreach file spec/clean [
			file: expand-env copy file
			target: rejoin [spec/objects object-path spec file]

			if debug? [?? target]
			if exists? target [
				;print [as-green "Removing object:" as-yellow to-local-file target]
				unless no-eval? [attempt [delete target]]
			]
		]
	]
	; delete also temporary object list file (collected during compilation)
	print-info "Preparing objects dir..."
	either exists? spec/objects/objects.txt [
		;probe spec/objects/objects.txt
		unless no-eval? [delete spec/objects/objects.txt]
	][	make-dir/deep spec/objects ]

	;-- prepare output file name and delete it if already exists          
	print-info "Preparing output file name..."
	out-file: clean-path rejoin [spec/output out-file]
	if none? suffix? out-file [
		switch system/platform [
			Windows [
				either find spec/lflags "-shared" [
					add-extension out-file %.dll
				][	add-extension out-file %.exe]
			]
			macOS
			Macintosh [
				if find spec/lflags "-shared" [
					add-extension out-file %.dylib

					if spec/version [
						unless find lflags "-current_version " [
							append lflags ajoin ["-current_version " spec/version SP]
						]
						unless find lflags "-compatibility_version " [
							append lflags ajoin ["-compatibility_version " spec/version SP]
						]
					] 
				]
			]
			Linux [
				if find spec/lflags "-shared" [
					add-extension out-file %.so
				]
			]
		]
	]

	if spec/bundle [
		switch/default system/platform [
			macOS [ try/with [prepare-macos-bundle spec] :on-error-throw ]
		][
			print-warn ["Bundle specified but not supported on this platform:" system/platform]
		]
	]

	add-env "_" undirize spec/objects
	;tmp-env: either windows? ["%_%"]["${_}"]
	tmp-env: either windows? ["$_\"]["$_/"]
	;?? tmp-env

	unless ccpp [
		any [
			all [spec/ccpp any [
				exists? ccpp: expand-env as file! copy form spec/ccpp
				exists? ccpp: expand-env as file! ajoin [spec/tools spec/ccpp]
			]]
			all [
				tmp: any [
					all [tmp: find/last copy cc "gcc"   head replace tmp "gcc"   "g++"    ]
					all [tmp: find/last copy cc "clang" head replace tmp "clang" "clang++"]
				]
				ccpp: either abs-path? tmp [
					all [exists? tmp  tmp]
				][	locate-tool/required tmp spec/arch ]
			]
			ccpp: cc
		]
	]
	add-env "CC" cc
	add-env "CCPP" ccpp

	if debug? [?? out-file]
	either exists? out-file [
		delete out-file
	][
		; make sure to create target directory if needed
		make-dir/deep first split-path out-file
	]

	;-- compile each file                                                       

	n: length? spec/files
	i: 0
	needs-cpp-linker?: false

	if n > 0 [
		unless system/options/quiet [
			print [lf as-yellow "Compiling" as-green n as-yellow either n = 1 ["file:"]["files:"]]
		]
	]
	foreach file spec/files [
		i: i + 1
		;file: expand-env copy file
		;?? file
		source-modified: query source: file 'modified
		unless source-modified [
			print-error ["Source file not found: " to-local-file file]
			print-failed
			exit
		]

		suffix: suffix? source
		;-- not sure if its needed, but why not
		;source-type: switch/default suffix [
		;	%.m   [ "-x objective-c "]
		;	%.cc  [ "-x objective-c "]
		;	%.c   [ "-x c "]
		;	%.cpp [ "-x c++"]
		;][	"" ]
		source-type: ""

		compile: "$CC"
		if cpp?: find cpp-extensions suffix [
			needs-cpp-linker?: true
			compile: "$CCPP"
		]

		obj: object-path spec file
		target: rejoin [spec/objects obj]
		target-short: rejoin [tmp-env obj]

		p: to integer! round 100 * i / n
		unless system/options/quiet [ prin rejoin [" [" pad/left p 4 "% ] "] ]

		either any [
			rebuild?
			none? target-modified: query target 'modified
			target-modified < source-modified
		][
			make-dir/deep first split-path target

			unless system/options/quiet [
				print [as-green "Building object:" as-yellow target-short]
			]

			eval-cmd/vvv [
				compile
				;source-type
				to-local-file source
				"-c" cflags
				either cpp? [cppflags][""]
				"$DEFINES $INCLUDES"
				"-o" to-local-file target-short ;-- using environment variable to hold temp location
			]
		][
			unless system/options/quiet [
				print ["^[[32mFile up to date^[[0m:" to-local-file target-short]
			]
		]
		store-object spec/objects/objects.txt target
	]

	foreach file spec/assembly [
		either any [
			all [
				'file == query file 'type
				source: file
			]
			source: get-file-with-extensions    file [%.S %.s %.sx]
		][
			store-object spec/objects/objects.txt source
		][
			print-error ["Assembly file not found: " mold file]
		]
	]

	;- compile resource file if needed
	if file? spec/resource [
		rc: locate-resource-compiler spec
		target: resource-object spec rc/1
		unless no-eval? [attempt [delete target]]
		eval-cmd/vvv form-resource-cmd spec rc/1 rc/2 target
		either any [no-eval?  exists? target][
			store-object spec/objects/objects.txt target
		][
			print-error ["Resource file not compiled:" as-red to-local-file spec/resource]
		]
	]
	
	archive-only?: find spec/lflags "-archive-only"

	;- linking ...
	if exists? spec/objects/objects.txt [
		if not archive-only? [
			unless system/options/quiet [
				print as-green "^/Linking binary:^/"
			]
			;append-flag lflags "-dynamiclib"
			;probe get-env "CC"
			eval-cmd/v [
				either needs-cpp-linker? ["$CCPP"]["$CC"]
				;"-v"
				"-o" out-file
				join "@" to-local-file spec/objects/objects.txt
				lflags "$DEFINES"
				libs
				shared
			]
		]

		if all [
			any [
				archive-only?
				find lflags "-shared"
			]
			;out-file ; does not have to exist!
		][
			print as-green "^/Making archive:^/"

			tmp: split-path out-file
			replace-extension tmp/2 %.a
			unless find/part tmp/2 %lib 3 [insert tmp/2 %lib]

			archive: join tmp/1 tmp/2

			delete archive

			unless ar [
				print-error ["AR tool not found!^/Compilation failed!"]
				exit
			]

			either host-macOS? [
				;print-error "FIXME: AR utility on macOS does not support input from @ file"
				;print-error "Archive file not created."
				tmp: rejoin [
					to-local-file ar
					" qc " to-local-file archive
					#" " replace/all read/string spec/objects/objects.txt LF #" "
				]
				eval-cmd/v tmp
			][
				eval-cmd/v rejoin [to-local-file ar " rcu " to-local-file archive #" " join "@" to-local-file spec/objects/objects.txt ]
			]
			if spec/compiler = 'gcc [
				ranlib: locate-tool 'ranlib spec/arch
				eval-cmd [to-local-file ranlib to-local-file archive]
			]
		]
	]

	finalize-build spec either archive-only? [archive][out-file]
] :nest-context

detect-arch: func [
	"Detects the architecture from -m32/-m64 compiler flags (the last one wins)"
	cflags [string! none!]
	/local p1 p2
][
	cflags: any [cflags ""]
	p1: find/last cflags "-m32 "
	p2: find/last cflags "-m64 "
	any [
		all [p1 any [none? p2 (index? p1) > (index? p2)] 'x32]
		all [p2 any [none? p1 (index? p1) < (index? p2)] 'x64]
		system/build/arch
	]
]

default-objects-dir: func [
	"Returns <temp>/<platform>-<compiler>-<arch>/<name>/ (spec/temp is a dir)"
	spec [map!]
	name [any-string! none!] "Output file name"
][
	as file! dirize ajoin [
		spec/temp
		normalize-file-name lowercase ajoin [
			system/platform #"-" spec/compiler #"-" spec/arch
			if spec/sanitize ["-asan"]  ;; never mix instrumented objects with plain ones
			if spec/coverage ["-cov"]
		]
		#"/"
		if name [normalize-file-name name]
	]
]

target-name: func [
	"Returns the output file name of a target (as used for its objects dir)"
	spec [map!]
	/local f
][
	if f: any [spec/exe-file spec/name spec/target] [
		f: to-rebol-file f
		if all [abs-path? f not dir? f] [f: second split-path f]
	]
	f
]

find-files: function [
	"Returns files with the extension found under the dir (relative paths)"
	dir [file!]
	ext [file!]
][
	out: copy []
	unless exists? dir [return out]
	scan: func [sub [file!] /local f][
		foreach f read join dir sub [
			either dir? f [scan join sub f][
				if ext = suffix? f [append out join sub f]
			]
		]
	]
	scan %""
	sort out
]

delete-gcda: function/with [
	"Deletes coverage counters (.gcda) of previous runs from the objects dir"
	dir [file!]
][
	files: find-files dir %.gcda
	unless empty? files [
		print-info ["Deleting" length? files "old coverage data files (.gcda)"]
		unless no-eval? [foreach f files [try [lib/delete join dir f]]]
	]
	files
] :nest-context

gcov-cmd: func [
	"Returns the gcov command for the compiler used"
	compiler [word! none!]
][
	case [
		host-macOS?        ["xcrun llvm-cov gcov"]  ;; Apple's `gcc` is clang
		compiler = 'clang  ["llvm-cov gcov"]
		'else              ["gcov"]
	]
]

gcov-int: func [
	"Returns the number of a gcov count (or line number), or none"
	str [string!]
	/local n
][
	all [
		parse str [any SP copy n some chars_numbers opt #"*" any SP]  ;; (`to integer! "-"` is 0)
		to integer! n
	]
]

merge-gcov-count: func [
	"Merges two gcov line counts (`-`, `#####`, `=====`, `N` or `N*`)"
	a [string!] b [string!]
	/local na nb
][
	if a = "-" [return b]
	if b = "-" [return a]
	na: gcov-int a
	nb: gcov-int b
	case [
		all [na nb] [ajoin [na + nb  if any [find a #"*" find b #"*"] #"*"]]
		na    [a]
		nb    [b]
		any [a = "#####" b = "#####"] ["#####"]
		'else [a]
	]
]

parse-gcov: function [
	"Parses `gcov --stdout` reports into the map: source -> lines (block of [count text])"
	text   [string!]
	result [map!] "Reports of the same source are merged"
	/local cnt num txt
][
	lines: none
	;; one pass over the text (it may have millions of lines)
	parse text [any [
		any SP copy cnt to #":" skip any SP copy num some chars_numbers #":"
		copy txt [to lf | to end] opt lf (
			if #"^M" = last txt [take/last txt]
			num: to integer! num
			case [
				num = 0 [
					if find/match txt "Source:" [
						src: copy skip txt 7
						unless lines: result/:src [lines: result/:src: copy []]
					]
				]
				none? lines []
				old: pick lines num [old/1: merge-gcov-count old/1 cnt]
				'else [
					if num > length? lines [append/dup lines none num - length? lines]
					poke lines num reduce [cnt txt]
				]
			]
		)
		| thru lf
	]]
	result
]

linked-gcno-files: func [
	"Returns .gcno files (relative to the objects dir) of the objects linked by the last build"
	objects [file!] "Absolute objects dir with objects.txt"
	/local out f
][
	out: copy []
	foreach line split read/string objects/objects.txt lf [
		trim line
		;; paths with spaces are quoted
		if all [#"^"" = first line  #"^"" = last line] [line: copy/part next line back tail line]
		if empty? line [continue]
		f: clean-path to-rebol-file line
		if all [%.o = suffix? f  f: find/match/tail f objects] [
			;; x.c.o -> x.c.gcno
			append out join head clear back tail copy f %gcno
		]
	]
	sort out
]

split-batches: func [
	"Splits values into batches limited by count and formed length (each batch has at least one value)"
	values    [block!]
	max-count [integer!]
	max-chars [integer!] "Including a space between values"
	/local out batch size
][
	out: copy []
	batch: copy []
	size: 0
	foreach v values [
		if all [
			not empty? batch
			any [max-count <= length? batch  max-chars < (size + 1 + length? form v)]
		][
			append/only out batch
			batch: copy []
			size: 0
		]
		append batch v
		size: size + 1 + length? form v
	]
	unless empty? batch [append/only out batch]
	out
]

gcov-message-kind: func [
	"Classifies a gcov stderr line: none (ignore), 'missing (no .gcda) or 'warning"
	line [string!]
][
	trim/tail line
	case [
		empty? line                         [none]
		find line "cannot open data file"   ['missing]
		find line "no functions found"      [none]  ;; source with data only
		'else                               ['warning]
	]
]

gcov-summary: func [
	"Returns [executed executable] line counts of a source"
	lines [block!]
	/local hit exe
][
	hit: exe: 0
	foreach l lines [
		if all [l  l/1 <> "-"] [
			exe: exe + 1
			if gcov-int l/1 [hit: hit + 1]
		]
	]
	reduce [hit exe]
]

form-gcov-report: func [
	"Forms a .gcov report of a source"
	src [string!] lines [block!]
	/local out n
][
	out: ajoin [pad/left copy "-" 9 ":" pad/left 0 5 ":Source:" src lf]
	n: 0
	foreach l lines [
		n: n + 1
		if l [append out ajoin [pad/left copy l/1 9 #":" pad/left n 5 #":" l/2 lf]]
	]
	out
]

gcov-report-file: func [
	"Returns the report file of a source (relative; mirrors the source tree)"
	src [string!]
	/local f
][
	f: to-rebol-file src
	if any [abs-path? f  find f %../] [
		;; source outside of the root
		if abs-path? f [f: copy next f]
		f: join %_external/ replace/all f %../ %__/
	]
	join f %.gcov
]

html-escape: func [
	"Escapes text for HTML"
	str [any-string!]
][
	escape-chars str #[#"&" "&amp;" #"<" "&lt;" #">" "&gt;" #"^"" "&quot;"]
]

gcov-level: func [
	"Returns the CSS class of a coverage level"
	hit [integer!] exe [integer!]
	/local p
][
	if exe = 0 [return "none"]
	p: hit * 100.0 / exe
	case [p >= 80 ["hi"]  p >= 50 ["med"]  'else ["lo"]]
]

form-pct: func [hit [integer!] exe [integer!]][
	either exe > 0 [join round/to hit * 100.0 / exe 0.1 #"%"]["-"]
]

gcov-html-file: func [
	"Returns the HTML page of a source (relative; mirrors the source tree)"
	src [string!]
	/local f
][
	f: gcov-report-file src
	join copy/part f find/last f %.gcov %.html
]

gcov-css: {body{font:14px/1.4 system-ui,sans-serif;margin:1.5em;color:#222;background:#fff}
a{color:#0645ad;text-decoration:none}a:hover{text-decoration:underline}
h1{font-size:1.3em;margin:0 0 .3em}.info{color:#666;margin-bottom:1em}
table{border-collapse:collapse}
.idx td,.idx th{padding:3px 10px;border-bottom:1px solid #eee;text-align:right}
.idx td:first-child,.idx th:first-child{text-align:left}
.idx th{cursor:pointer;user-select:none;background:#f5f5f5}
.bar{width:120px;height:10px;background:#f2c4c4;display:inline-block;vertical-align:middle}
.bar i{display:block;height:100%;background:#7cc47c}
.hi{color:#1a7f1a}.med{color:#a07000}.lo{color:#c62828}.none{color:#888}
.src{font:13px/1.35 ui-monospace,Menlo,Consolas,monospace;tab-size:4;width:100%}
.src td{padding:0 8px;white-space:pre;vertical-align:top}
.src td.n{color:#999;text-align:right;user-select:none}
.src td.c{text-align:right;user-select:none;border-right:1px solid #ddd}
.src tr.h td.c{background:#d7f0d7}.src tr.h td.t{background:#eef9ee}
.src tr.p td.c{background:#f6e7b0}.src tr.p td.t{background:#fdf6dc}
.src tr.m td.c{background:#f4c7c7}.src tr.m td.t{background:#fdeaea}
.src tr:target td{outline:2px solid #4a8be0}
@media (prefers-color-scheme:dark){body{background:#1e1e1e;color:#ddd}a{color:#8ab4f8}
.idx td,.idx th{border-color:#333}.idx th{background:#2a2a2a}.info,.src td.n{color:#888}
.src tr.h td.c{background:#244d24}.src tr.h td.t{background:#1d331d}
.src tr.p td.c{background:#5a4a14}.src tr.p td.t{background:#3a3214}
.src tr.m td.c{background:#5c2525}.src tr.m td.t{background:#3a1d1d}
.hi{color:#7cd17c}.med{color:#e0b84a}.lo{color:#f07a7a}}
}

form-gcov-html: func [
	"Forms the HTML page of a source"
	src   [string!]
	lines [block!]
	top   [string!] "Relative path to the report root (e.g. ../../)"
	/local out n c hit exe cls cnt
][
	set [hit exe] gcov-summary lines
	out: make string! 100 * length? lines
	append out ajoin [
		{<!DOCTYPE html><html><head><meta charset="utf-8"><title>} html-escape src
		{</title><link rel="stylesheet" href="} top {coverage.css"></head><body>}
		{<h1>} html-escape src {</h1><div class="info"><a href="} top {index.html">index</a> | lines: }
		{<b class="} gcov-level hit exe {">} form-pct hit exe {</b> (} hit "/" exe
		{) | keys <b>n</b>/<b>p</b>: next/previous unvisited line</div><table class="src">}
	]
	n: 0
	foreach l lines [
		n: n + 1
		c: any [all [l l/1] "-"]
		cnt: gcov-int c
		cls: case [
			c = "-"         [""]
			none? cnt       [" class=m"]
			find c #"*"     [" class=p"]
			'else           [" class=h"]
		]
		append out ajoin [
			{<tr id=L} n cls {><td class=n>} n {</td><td class=c>}
			case [c = "-" [""]  cnt [cnt]  'else ["0"]]
			{</td><td class=t>} either l [html-escape l/2][""] {</td></tr>^/}
		]
	]
	append out {</table><script>
var m=[].slice.call(document.querySelectorAll("tr.m,tr.p")),i=-1;
document.onkeydown=function(e){if(!m.length||e.ctrlKey||e.metaKey||e.altKey)return;
if(e.key=="n")i=Math.min(i+1,m.length-1);else if(e.key=="p")i=Math.max(i-1,0);else return;
location.hash=m[i].id;}
</script></body></html>}
	out
]

form-gcov-index: func [
	"Forms the index page of coverage reports"
	name  [any-string!]
	rows  [block!] "[source hit executable ...]"
	/local out hit exe total-hit total-exe p
][
	total-hit: total-exe: 0
	foreach [src hit exe] rows [total-hit: total-hit + hit  total-exe: total-exe + exe]
	out: make string! 200 * length? rows
	append out ajoin [
		{<!DOCTYPE html><html><head><meta charset="utf-8"><title>Coverage: } html-escape form name
		{</title><link rel="stylesheet" href="coverage.css"></head><body>}
		{<h1>Coverage: } html-escape form name {</h1><div class="info">lines: <b class="}
		gcov-level total-hit total-exe {">} form-pct total-hit total-exe {</b> (} total-hit "/" total-exe
		{) | generated } now/date { } now/time {</div><table class="idx"><thead><tr>}
		{<th>Source</th><th>Coverage</th><th>%</th><th>Lines</th></tr></thead><tbody>^/}
	]
	foreach [src hit exe] rows [
		p: either exe > 0 [hit * 100.0 / exe][0]
		append out ajoin [
			{<tr><td><a href="} html-escape to-posix-file gcov-html-file src {">} html-escape src
			{</a></td><td data-v="} p {"><span class="bar"><i style="width:} to integer! p {%"></i></span></td>}
			{<td class="} gcov-level hit exe {" data-v="} p {">} form-pct hit exe
			{</td><td data-v="} exe {">} hit "/" exe {</td></tr>^/}
		]
	]
	append out {</tbody></table><script>
document.querySelectorAll(".idx th").forEach(function(th,c){var d=1;th.onclick=function(){
var tb=th.closest("table").tBodies[0],r=[].slice.call(tb.rows);d=-d;
r.sort(function(a,b){var x=a.cells[c],y=b.cells[c];
if(c==0)return d*x.textContent.localeCompare(y.textContent);
return d*(parseFloat(x.dataset.v)-parseFloat(y.dataset.v));});
r.forEach(function(e){tb.appendChild(e);});};});
</script></body></html>}
	out
]

form-gcov-row: func [
	"Forms a line of the coverage summary"
	name [string!] hit [integer!] exe [integer!]
	/local p pct
][
	p: either exe > 0 [round/to hit * 100.0 / exe 0.1][none]
	pct: pad/left either p [join p #"%"]["-"] 7
	pct: case [
		none? p  [pct]
		p >= 80  [as-green  pct]
		p >= 50  [as-yellow pct]
		'else    [as-red    pct]
	]
	ajoin ["  " pct "  " pad/left ajoin [hit #"/" exe] 13 "  " name]
]

do-gcov: function/with [
	"Makes gcov reports of a target in coverage/<name>/ (from its existing coverage data)"
	spec [map!]
][
	spec/coverage: true
	foreach [k v] defaults [unless spec/:k [spec/:k: v]]
	name: target-name spec
	unless spec/arch [spec/arch: detect-arch spec/cflags]
	objects: clean-path any [spec/objects default-objects-dir spec name]
	files: find-files objects %.gcno
	;; objects of sources removed from the build stay in the dir
	if exists? objects/objects.txt [
		n: length? files
		files: intersect files linked-gcno-files objects
		if n > length? files [
			print-info ["Skipped" n - length? files "object(s) not in the last build"]
		]
	]
	if empty? files [
		print-error ["No coverage data found in:" as-red to-local-file objects]
		print-info  "Build the target with --coverage and run it first."
		return false
	]
	;; relative sources (headers) are relative to where they were compiled
	root: clean-path any [spec/root what-dir]
	out-dir: clean-path rejoin [%coverage/ normalize-file-name any [name "target"] #"/"]
	q: either host-windows? [func [a][quote-cmd-arg/line a]][:quote-sh-arg]
	cmd: ajoin [gcov-cmd spec/compiler " --stdout --source-prefix " q lib/to-local-file undirize copy root]
	reports: make map! 100
	missing: 0
	failed?: false
	pushd/quiet root
	;; gcov is called in batches (also as cmd.exe limits a command line to 8191 chars)
	args: collect [foreach f files [keep q lib/to-local-file join objects f]]
	done: 0
	foreach batch split-batches args 20 6000 - length? cmd [
		line: ajoin [cmd SP ajoin/with batch SP]
		print-more ["EVAL:^[[0;33m" line]
		unless no-eval? [
			out: make string! 100000
			err: make string! 1000
			if 0 <> call/shell/wait/output/error line out err [failed?: true]
			parse-gcov out reports
			foreach l split err lf [
				switch gcov-message-kind l [
					missing [missing: missing + 1]
					warning [print-warn l]
				]
			]
		]
		done: done + length? batch
		unless system/options/quiet [
			print ajoin [
				" [" pad/left to integer! round 100 * done / length? files 4 "% ] "
				as-green "gcov: " done " of " length? files " objects"
			]
		]
	]
	popd/quiet

	;; reports of a previous run
	foreach ext [%.gcov %.html] [
		foreach f find-files out-dir ext [try [lib/delete join out-dir f]]
	]
	rows: copy []
	total-hit: total-exe: 0
	dirs: make map! 50   ;; each report dir is made only once
	n: length? reports
	done: 0
	step: max 1 to integer! n / 10
	foreach [src lines] reports [
		set [hit: exe:] gcov-summary lines
		total-hit: total-hit + hit
		total-exe: total-exe + exe
		file: join out-dir gcov-report-file src
		dir: first split-path file
		unless dirs/:dir [make-dir/deep dir  dirs/:dir: true]
		write file form-gcov-report src lines
		;; HTML page next to it
		top: ajoin collect [loop -1 + length? split gcov-report-file src #"/" [keep "../"]]
		write join out-dir gcov-html-file src form-gcov-html src lines top
		repend rows [src hit exe]
		done: done + 1
		if all [not system/options/quiet  any [done = n  0 = remainder done step]][
			print ajoin [
				" [" pad/left to integer! round 100 * done / n 4 "% ] "
				as-green "reports: " done " of " n " sources"
			]
		]
	]
	sort/skip rows 3
	write out-dir/coverage.css gcov-css
	write out-dir/index.html form-gcov-index name rows
	unless system/options/quiet [
		print as-yellow ajoin [lf "Coverage of " name " (lines executed):"]
		foreach [src hit exe] rows [print form-gcov-row src hit exe]
		print form-gcov-row "TOTAL" total-hit total-exe
		print ""
	]
	if missing > 0 [
		print-info [missing "of" length? files "objects were never executed (no .gcda)"]
	]
	if failed? [print-error "gcov reported an error!"]
	print-info ["Reports:" as-green to-local-file out-dir/index.html]
	not failed?
] :nest-context

probe-spec: func[spec [map!] values [block!] /local val data][
	foreach key values [
		val: spec/:key
		unless any [
			none? val
			all [series? val empty? val]
		][
			if block? val [new-line val true]
			;; backward compatibility theak...
			data: [key mold val]
			if system/version < 3.21.20 [data: reduce data]
			print-debug format [$0.32 9 ": " $33 ] data
		]
	]
]

preprocess: func [
	spec [block! file!]
][
	spec: either block? spec [ copy spec ][ load spec ]
	process-source/only spec 0
	spec
]

finalize-build: closure/with [spec [map!] file [file! none!] /no-fail][
	unless file [return true]
	if file = spec/script [
		;- special case, where result is just a preprocessed script
		if 'file = exists? out-file: file [
			print-ready
			return true
		]
		unless no-fail [print-failed]
		return true ; true, because we don't want any other warning in this case!
	]
	if any [
		'file = exists? out-file: file
		'file = exists? out-file: join file %.exe
		'file = exists? out-file: join file %.dll
	][
		;- output is a result of compilation, so we may sign, strip, compress, etc.
		if all [host-macOS? spec/sign <> false][
			if any [
				; 1. sign is environment variable...
				all [
					string? spec/sign
					#"$" = first spec/sign
					sign: get-env next spec/sign
				]
				; 2. sign is user defined string
				string? sign: spec/sign
				; 3. try hardcoded environment variable
				sign: get-env "SISKIN_SIGN_IDENTITY"
			][
				unless valid-sign-identity? sign [
					print-error "Sign identity defined but not found as a valid one!"
					print-info "Use `security find-identity -v -p codesigning` to list identities."
					print-info "Store identity in SISKIN_SIGN_IDENTITY environmental variable."
					sign: none
				]
			]
		]

		if all [spec/strip not debug?] [
			case [
				spec/sanitize [
					print-warn "Not using STRIP for a sanitized build"
				]
				all [macOS? spec/sign <> false not sign][
					print-error "Not using requested STRIP as it would invalidate a signature!"
					print-error "There is no available sign identity to re-sign!"
				]
				force-compiler = @msvc [
					print-warn "Not using the STRIP utility for MSVC builds (`/DEBUG:NONE` option used instead)"
				] 
				'else [
					try/with [do-strip spec out-file][print-error system/state/last-error]
				]
			]
		]
		if spec/upx [
			either spec/sanitize [
				print-warn "Not using UPX for a sanitized build"
			][	try/with [do-upx out-file][print-error system/state/last-error] ]
		]

		if host-macOS? [
			if all [
				fix-install-name spec out-file
				not sign
			][
				;; install_name_tool invalidates the linker's ad-hoc signature
				eval-cmd/v/no-quit ["codesign --force --sign -" out-file]
			]
			if sign [
				eval-cmd/v combine [
					{codesign --sign "} (sign) {" -f}
					(if spec/entitlements [join " --entitlements " spec/entitlements])
					" -o runtime " (out-file)
				]
			]

			if app-file [
				;- force Finder to update its cache
				eval-cmd/v [%touch app-file]
			]

			;- print info about the output
			if system/options/log/siskin > 1 [
				eval-cmd/v ["file" out-file]
				eval-cmd/v ["otool -L" out-file]
			]
		]
		if file? out-file-override [
			out-file: move-file out-file out-file-override
		]
		if gzip? [
			out-file: try/with [gzip-file out-file][
				print-error system/state/last-error
				out-file ;= return original file name
			]
		]
		print-ready
		return true
	]
	unless no-fail [print-failed]
	false
] :nest-context

clone-gits: function/with [
	gits [block! url!]
][
	unless block? gits [gits: reduce [gits]]
	if empty? gits [exit]
	found-git?: false
	forall gits [
		git: first gits
		branch: all [
			any [refinement? gits/2 tuple? gits/2]
			first gits: next gits
		]
		print-info ["Using git:" as-yellow git]
		dir: get-git-dir git
		unless found-git? [
			locate-tool 'git none
			found-git?: true
		]
		;; updates are handled per target in `build-target`
		unless exists? dir [
			cmd: copy ["git clone" git "--depth 1 --quiet"]
			if branch [append cmd ["--branch" branch]]
			res: either find/match git https:// [
				eval-cmd/v cmd
			][	eval-cmd/no-pipe/v cmd ] ; using no-pipe as it may require user input

			if res = 0 [
				print-info "Project cloned successfuly."
			]
		]
	]
] :nest-context

;convert-scripts: func[
;	action-code
;	/local dir result
;][
;	result: copy []
;	parse action-code [any[
;		'in-dir set dir file! (
;			make-dir/deep dir
;			in-dir dir [
;
;			]
;
;		)
;	]]
;]

eval-code: function/with [
	spec [map!]
	code [block!]
	/local arg1 arg2 p args tmp err act
][
	if debug? [
		probe what-dir
		prin "eval-code -> " ?? code
	]
	parse code [any[
		'action set arg1 word! (
			act: select spec/actions arg1
			either act [
				print ["Evaluating action:" as-green arg1]
				if act/title [ print as-yellow act/title ]
				eval-code spec act/code
			][
				print ["** Action not found!:" as-red arg1]
			]

		)
		|
		'needs set arg1 [word! | block!] ( prep-needs arg1 spec/arch )
		|
		'in-dir set arg1 file! set arg2 block! (
			;?? arg1 ?? arg2
			make-dir/deep arg1
			pushd arg1
			attempt [eval-code spec arg2]
			popd
		)
		|
		'cmake set arg1 file! set arg2 [string! | none! | none] (
			eval-cmd/v ['cmake arg1 arg2]
		)
		|
		'do [
			set arg1 file! set arg2 [block! | string! | none! | none] (
				try/with [do/args arg1 prep-do-args arg2] :on-error-warn
			)
			| set arg1 block! (
				try/with [
					fn: function/with [spec] arg1 :nest-context
					fn spec
				] :on-error-warn
			)
		]
		|
		'preprocess set arg1 file! set arg2 [file! | none! | none] (
			arg2: any [arg2 spec/name spec/target arg1]
			unless abs-path? arg2 [
				arg2: clean-path rejoin [spec/output arg2]
			]
			unless spec/script [spec/script: arg2]
			preprocess-rebol arg1 arg2
		)
		| 'Rebol2 set val string! (do-rebol2 val)
		| 'python set val file! (
			eval-cmd/v [locate-tool 'python none val]
		)
		| 'Red set val file! (
			eval-cmd/v [any [get-env-file "RED_CLI" locate-tool 'red none] val]
		)
		| 'msbuild set val file! set args string! (
			either host-windows? [
				locate-tool 'msbuild none   ;; finds VS via vswhere and adds MSBuild to PATH
				eval-cmd/v ['msbuild val args]
			][	print-error "The `msbuild` pre-build command is available only on Windows" ]
		)
		| 'call set val [file!]  (
			if rel-path? val [insert val what-dir]
			eval-cmd/v join " CALL " to-local-file val
		)
		| 'cmd set dir [file! | none!] set val string! (
			;print ["cmd." mold dir]
			val: expand-env val
			if dir [
				if not exists? dir [make-dir/deep dir]
				pushd dir
			]
			foreach line split val lf [
				line: trim/head/tail line
				unless empty? line [
					eval-cmd/v line
				]
			]
			if dir [popd]
		)
		| 'pushd set val file! (pushd val)
		| 'popd (popd)
		|
		p:
		1 skip (
			print-error ["Unknown cmd:" as-red mold/flat first p]
		)
	]]
] :nest-context


windows?: does [system/platform = 'Windows]
macOS?:   does [did find [macOS Macintosh] system/platform]
linux?:   does [system/platform = 'Linux]
openbsd?: does [system/platform = 'OpenBSD]
freebsd?: does [system/platform = 'FreeBSD]
netbsd?:  does [system/platform = 'NetBSD]
dragonflybsd?: does [system/platform = 'DragonFlyBSD]
haiku?:   does [system/platform = 'Haiku]
turris?:  does [system/platform = 'Turris]
posix?:   does [did find [linux macos openbsd freebsd netbsd dragonflybsd macintosh haiku turris] system/platform]
BSD?:     does [did find [macos openbsd freebsd netbsd dragonflybsd] system/platform]
WASM?:    does [system/platform = 'WASM]

;; host checks (not affected by `--platform` override)
host-windows?: does [system/real-platform = 'Windows]
host-macOS?:   does [did find [macOS Macintosh] system/real-platform]

print-error: func[err][ sys/log/error 'SISKIN any [err system/state/last-error] ]
print-info:  func[msg][ sys/log/info  'SISKIN msg ]
print-debug: func[msg][ sys/log/debug 'SISKIN msg ]
print-more:  func[msg][ sys/log/more  'SISKIN msg ]
print-warn:  func[msg][ sys/log/info  'SISKIN as-purple form reduce msg]


print-bird: does [
	prin {
^[[1;31m           .-.
^[[1;31m          /'v'\ 
^[[1;31m         (/^[[0;31muOu^[[1;31m\)}
]
print-ready: closure/with [][
	result: query out-file [name size date]
	unless result/name [print-failed exit]
	print-bird
	prin {^/^[[0;32m═[^[[1mSISKIN^[[0;32m]══^[[1;31m"^[[0;32m═^[[1;31m"^[[0;32m═>  ^[[1mBuild READY}
	prin {^/^[[0;32m │}
	prin {^/^[[0;32m └──────[ FILE ]: ^[[m} prin to-local-file result/name
	prin {^/^[[0;32m        [ SIZE ]: ^[[m} prin               result/size
	prin {^/^[[0;32m        [ DATE ]: ^[[m} prin               result/date
	prin {^/^[[0;32m        [ TIME ]: ^[[m} prin now/time/precise - timestamp
	prin "^/^/^[[m"
	result
] :nest-context

print-failed: closure/with [][
	result: result-code
	if result = 0 [result: "output not found!"]
	print-bird
	print ajoin [{^/^[[0;31m═[^[[1mSISKIN^[[0;31m]══^[[1;31m"^[[0;31m═^[[1;31m"^[[0;31m═>  ^[[1mBuild failed (} result {)^[[m}]
	none
] :nest-context


force-relative-file: func[file][
	either abs-path? file [next file][file]
]

object-path: function/with [
	"Returns object file path (relative to objects dir) for a source file"
	spec [map!] file [file!]
][
	root: dirize any [spec/root nest-root]
	join any [
		all [find/match file root  skip file length? root]  ;; source inside the nest root
		force-relative-file file                            ;; outside: keep its absolute path
	] %.o
] :nest-context

pad: func[
	str n
	/left "Pad the string on left side" 
	/with c [char!] "Pad with char" 
][
	unless string? str [str: form str] 
	head insert/dup 
	any [all [left str] tail str] 
	any [c #" "] (n - length? str)
]

env-chars: charset [#"A" - #"Z" #"a" - #"z" #"_" #"0" - #"9"]
expand-env: function [
	"Expands possible posix-like system environmental variables (for example $PATH)"
	value [any-string!] "Input value (modified)"
][
	parse value [any [
		to #"$" [
			s: 1 skip [
				  #"{" copy var: to #"}" 1 skip 
				|      copy var: some env-chars
			] e: (
				;?? var
				if env: get-env var [
					if file? value [env: to-rebol-file env]
					change/part s env e 
				]
			) :e
			| 1 skip
		]
	]]
	value
]

get-env-file: func [
	"Returns an env var as a Rebol file, or none"
	name [string!]
][
	all [name: get-env name  to-rebol-file name]
]

as-env: func[val][
	ajoin either host-windows? [
		[#"%" val #"%"]
	][	["${" val #"}"]]
]

prep-do-args: function [
;;	"Normalizes `do %script args` arguments into a block (env vars expanded)"
	args [block! string! none!]
][
	case [
		none?   args [none]
		;string? args [transcode expand-env copy args]
		string? args [reduce [expand-env copy args]]
		'else [
			args: copy/deep args
			forall args [if string? args/1 [expand-env args/1]]
			args
		]
	]
]

take-script-args: function [
	"Extracts `--script file [--args value]` from command line args; returns [script args]"
	args [block!] "Command line args starting with --script (modified)"
][
	script: to-rebol-file take remove args
	if rel-path? script [insert script system/options/path]
	if "--args" = first args [
		take args
		val: transcode any [take args ""]
		;; one molded string or block (as emitted) -> unwrap it
		if all [1 = length? val any [string? val/1 block? val/1]] [val: val/1]
		if string? val [val: reduce [val]] ;; already expanded by the emitter
		args: append val args ;; keep any extra argv as strings
	]
	reduce [script args]
]

run-script: function [
	"Evaluates a script like Rebol's own top-level script (its QUIT ends the process with its code)"
	script [file!]
	args   [block! none!]
][
	;; Not DO, because it catches QUIT: `quit/return 1` would end as exit code 0
	;; (see the evaluation of the script argument in sys-start.reb).
	set [dir: file:] split-path script
	change-dir dir
	code: load/header/as file 'unbound
	hdr: first code
	system/script: make system/standard/script compose/only [
		title:  (select hdr 'title)
		header: (hdr)
		parent: none
		path:   (what-dir)
		args:   (args)
	]
	switch/default select hdr 'type [
		module [
			code: reduce [first+ code code]
			if object? tmp: sys/do-needs/no-user first code [append code tmp]
			lib/import (make module! code)
		]
		private [
			code: reduce [first+ code code]
			if object? tmp: sys/do-needs/no-user first code [append code tmp]
			make module! code
		]
	][
		sys/do-needs first+ code
		do intern code
	]
]

on-error-quit: func[err][
	print-error err
	;popd
	quit/return either error? err [err/code][1]
]
on-error-throw: func[err][
	print-error err
	do err
]
on-error-warn: func[err [error!]][
	print err
	wait 0:0:2
	;ask "Continue?^[[0m"
]

attempt: func[code [block!] /local err][
	try/with code :on-error-throw
]

preprocess-rebol: function/with [
	input  [file!]
	output [file!]
][
	print-info  ["Preprocess Rebol source:" as-green to-local-file input]
	print-debug ["Preprocessed output:    " as-green to-local-file output]
	set [dir: input:] split-path input
	pushd dir
	try/with [
		make-dir/deep first split-path output
		blk: load/header input
		hdr: take blk
		process-source blk 0
		unless no-eval? [
			save/header output blk hdr
		]
	] :on-error-warn
	popd
] :nest-context

pushd: function [
	target [file!]
	/quiet
][
	dir: what-dir
	if dir <> target [
		attempt [target: change-dir target]	
		unless quiet [print-info ["Changed directory to:" as-green to-local-file target]]
	]
	append dirs-stack dir
	target
]
popd: function [
	/quiet
][
	try/with [
		dir: take/last dirs-stack
		if dir <> what-dir [
			change-dir dir
			unless quiet [print-info ["Changed directory to:" as-green to-local-file what-dir]]
		]
	] :on-error-warn
]

;- dir tracking for generated scripts (used by project emitters)
emit-dirs: copy []
emit-pushd: func [
	"Tracks a dir change in a generated script; returns the absolute target dir"
	target [file!]
][
	if #"/" <> first target [
		target: clean-path join dirize any [last emit-dirs emit-base what-dir]target
	]
	append emit-dirs target
	target
]
emit-popd: func [
	"Tracks a return from a dir change in a generated script; returns the dir to go back to"
][
	take/last emit-dirs
	any [last emit-dirs emit-base what-dir]
]

emit-base: none
emit-reset: func [
	"Starts dir tracking for a generated script"
	base [file!] "Dir the script starts in"
][
	clear emit-dirs
	emit-base: clean-path dirize base
]

delete: function/with [
	"Delete file if exists (ignored on test run)"
	file [file!]
][
	if exists? file [
		print-info ["Deleting:" as-green to-local-file file]
		unless no-eval? [
			try/with [lib/delete file] :on-error-throw
		]
	]
] :nest-context

normalize-file-name: func[
	name [any-word! any-string! any-path!]
	/local p
][
	name: form name
	parse name [
		some [end | some chars-file | p: (p: change p #"-") :p]
	]
	to file! name
]

to-local-file: function [
	file [file! string!]
	/no-quote "Don't quote even when found spaces"
][
	file: lib/to-local-file file
	any [
		all [
			not no-quote
			find file #" "
			ajoin [#"^"" file #"^""]
		]
		file
	]
]

get-relative-path: function [
	"Returns `path` relative to the `base` directory"
	path [file!] base [file!]
][
	path: split clean-path/only path #"/"
	base: split clean-path/only dirize base #"/"
	take/last base          ;-- remove the empty part
	while [all [path/1 path/1 = base/1]] [remove path remove base]
	insert/dup path ".." length? base
	file: to file! any [first path %""]
	while [not tail? path: next path][append append file #"/" path/1]
	file
]

to-posix-file: either system/platform = 'windows [
	func [path [file! string!]][
		;; Siskin’s own to-local-file adds quotes around paths with spaces, and the emitters never did that.
		;; so using `lib/to-local-file`
		escape-chars lib/to-local-file path #[#"\" #"/"]
	]
][
	:lib/to-local-file
]

append-flag: func[flags [string!] flag [string!]][
	flag: append trim/tail flag #" "
	unless find "-`" flag/1 [insert flag #"-"]
	unless find flags flag [append flags flag]
	flags
]

add-flag: func[dest [map!] flag [any-word! any-string!] /local pos][
	if any-string? flag [
		expand-env flag
	] 
	flag: any [
		select [
			NSL "-nostdlib"
		] flag
		;or...
		(
			flag: form flag
			unless find "-`" flag/1 [insert flag #"-"]
			flag
		)
	]
	either find [
		"-mconsole"
		"-mwindows"
		"-static"        ;-- On systems that support dynamic linking, this overrides -pie and prevents linking with the shared libraries.
		"-shared"        ;-- Produce a shared object which can then be linked with other objects to form an executable.
		"-nostdlib"
		"-nodefaultlibs"
		"-nostartfiles"
		"-pie"           ;-- Produce a dynamically linked position independent executable on commands that support it
		"-no-pie"        ;-- Don’t produce a dynamically linked position independent executable.
		"-static-pie"    ;-- Produce a static position independent executable on commands that support it.
		"-pthread"       ;-- Link with the POSIX threads library.
		"-rdynamic"      ;-- Pass the flag -export-dynamic to the ELF linker, on commands that support it.
		"-strip-all"
		"-s"             ;-- Remove all symbol table and relocation information from the executable.
		;@@ TODO: add more once needed!

		"-archive-only"
	] flag [
		switch flag [
			"-mconsole" [if pos: find dest/lflags "-mwindows " [remove/part pos 10]]
			"-mwindows" [if pos: find dest/lflags "-mconsole " [remove/part pos 10]]
		]
		;linker only flags
		append-flag dest/lflags flag
	][
		append-flag dest/cflags flag
		append-flag dest/lflags flag
	]
]

split-flags: func[
	"Splits whitespace separated flags (no quoting support)"
	str [string! none!]
	/local ws nw f
][
	unless str [return copy []]
	ws: charset " ^-^M^/"
	nw: complement ws
	collect [parse str [any [some ws | copy f some nw (keep f)]]]
]

normalize-defines: function [
	"Converts define values to raw strings (legacy shell-escaped quotes are unescaped)"
	spec [map!]
][
	defs: spec/defines
	forall defs [
		def: defs/1: either any-string? defs/1 [copy defs/1][form defs/1]
		if find def {\"} [
			print-warn ["Define uses legacy shell escaping (write raw quotes):" as-red def]
			def: defs/1: unquote-sh def
		]
	]
	spec
]

unquote-sh: function [
	"Removes sh double-quote quoting: unescaped `^"` dropped, `\^"` and `\\` unescaped"
	str [string!]
][
	out: make string! length? str
	parse str [any [
		  #"\" set c: [#"^"" | #"\"] (append out c)
		| #"^""
		| set c: skip (append out c)
	]]
	out
]

form-define-flags: function [
	"Forms defines as compiler flags for a host command line"
	defines [block!]
	/posix "Force sh quoting (default: by host)"
][
	out: make string! 100
	foreach def defines [
		def: join "-D" def
		append out SP
		append out either any [posix not host-windows?] [
			quote-sh-arg def
		][	quote-cmd-arg/line def ]
	]
	out
]

apply-extra-flags: function/with [
	"Adds flags from SISKIN_* environment variables and CLI options"
	spec [map!]
][
	sources: reduce [
		;; kind      label               value
		'cflags    "SISKIN_CFLAGS"    get-env "SISKIN_CFLAGS"
		'lflags    "SISKIN_LFLAGS"    get-env "SISKIN_LFLAGS"
		'cppflags  "SISKIN_CPPFLAGS"  get-env "SISKIN_CPPFLAGS"
		'defines   "SISKIN_DEFINES"   get-env "SISKIN_DEFINES"
		'undefines "SISKIN_UNDEFINES" get-env "SISKIN_UNDEFINES"
		'cflags    "--cflags"         cli-cflags
		'lflags    "--lflags"         cli-lflags
		'cppflags  "--cppflags"       cli-cppflags
		'defines   "--define"         cli-defines
		'undefines "--undefine"       cli-undefines
	]
	undefs: copy []
	foreach [kind label value] sources [
		vals: either block? value [value][split-flags value]
		if empty? vals [continue]
		label: ajoin ["(" label "):"]
		print-info ["Extra" kind label as-green form vals]
		switch kind [
			cflags    [foreach f vals [add-flag spec copy f]]
			lflags    [foreach f vals [append-flag spec/lflags copy f]]
			cppflags  [foreach f vals [append-flag spec/cppflags copy f]]
			defines   [foreach d vals [append spec/defines copy d]]
			undefines [append undefs vals]
		]
	]
	;; undefines are applied last, so they win over nest, env and CLI defines
	foreach name undefs [
		remove-each def spec/defines [
			d: form def
			any [d == name  find/match/case d join name #"="]
		]
	]
] :nest-context

apply-coverage: function/with [
	"Adds flags for a gcov code coverage build"
	spec [map!]
][
	if force-compiler = @msvc [
		print-warn "Code coverage is not supported for MSVC builds!"
		exit
	]
	print-info "Coverage build (--coverage -O0 -g)"
	;; appended last, so -O0 wins over the nest's optimization
	foreach f ["--coverage" "-O0" "-g"] [add-flag spec copy f]
	;; coverage data needs the binary as it was linked
	spec/strip: false
	spec/upx: false
	spec/coverage: true
] :nest-context

apply-compiler-override: function/with [
	"Overrides the nest's compiler from `--cc` or SISKIN_CC"
	spec [map!]
][
	cc: any [cli-cc get-env "SISKIN_CC"]
	if any [none? cc empty? cc: trim copy cc no-comp?] [exit]
	cc: to-rebol-file cc
	name: copy second split-path cc
	foreach ext [%.exe %.cmd %.bat] [clear-extension name ext]
	spec/compiler: to word! to string! name
	spec/ccpp: none   ;; derive C++ driver from the new compiler
	spec/cc: either find cc #"/" [
		;; a path; relative to where Siskin was started
		either abs-path? cc [cc][clean-path join root-dir cc]
	][	none ]        ;; just a name; resolved by `locate-tool`
	print-info ["Compiler override:" as-green spec/compiler as-yellow any [spec/cc ""]]
] :nest-context

sanitize-blocker: function/with [
	"Returns why AddressSanitizer can't be used for the spec, or none when it can"
	spec [map!]
][
	cc: form any [spec/compiler ""]
	case [
		force-compiler = @msvc  ["not supported in generated MSVC projects"]
		force-compiler = @xcode ["not supported in generated Xcode projects"]
		empty? cc               ["no compiler"]
		find cc "clang-cl"      ["clang-cl is not supported"]
		not any [find cc "gcc" find cc "clang" find cc "emcc"] [
			ajoin ["compiler " cc " is not supported"]
		]
		windows? ["not supported on Windows"]
		find [OpenBSD Haiku Turris] system/platform [
			ajoin ["not supported on " system/platform]
		]
	]
] :nest-context

apply-sanitize: function/with [
	"Adds AddressSanitizer flags when `--sanitize` is used and supported"
	spec [map!]
][
	unless sanitize? [exit]
	if reason: sanitize-blocker spec [
		print-warn ["Sanitizer not used:" reason]
		exit
	]
	add-flag spec copy "-fsanitize=address"               ;; compiler and linker
	append-flag spec/cflags copy "-fno-omit-frame-pointer"
	append-flag spec/cflags copy "-g"                     ;; readable reports
	spec/sanitize: true
	print-info ["Sanitizer:" as-green "address"]
] :nest-context

eval-cmd: function/with [
	cmd /no-pipe /no-quit /log log-file [file!]
	/v    "print info"
	/vv   "print more"
	/vvv  "print debug"
	/force "evaluate even when no-eval is used"
][
	result-code: 0
	if block? cmd [
		attempt [cmd: reduce cmd]
		local: copy ""
		;?? cmd
		parse cmd [any [
			set val [word!] (append append local val #" ")
			|
			set val file! (
				val: to-local-file val
				append append local val #" "
			)
			|
			set val string! (
				append append local expand-env copy val #" "
			)
			|
			none! ; skip
			| set val 1 skip (append append local :val #" ")
		]]
		cmd: local
		;?? cmd
	]
	case [
		vvv [print-more  ["EVAL:^[[0;33m" cmd]]
		vv  [print-debug ["EVAL:^[[0;33m" cmd]] 
		v   [print-info  ["EVAL:^[[0;33m" cmd]]
	]

	cmd: expand-env copy cmd

	; there may be case, where evaluation is needed even when no-eval? is true
	; for example when just making xcode project without actually trying to build it
	if all [no-eval? not force] [exit]

	if log [
		if exists? log-file [try [lib/delete log-file]]
		append cmd rejoin [" > " to-local-file log-file]
		no-pipe: true
	]

	;clear err

	either no-pipe [
		result-code: call/wait/shell cmd
		if all [file? log-file exists? log-file] [
			either result-code <> 0 [
				print-error read/string log-file
			][	print read/string log-file ]
			delete log-file
		]
		if result-code <> 0 [
			if CI? [quit/return 1]
			ask as-purple "^/Press enter to continue."
		]
	][
		try/with [result-code: call/wait/shell cmd] :print-error
		if all [
			result-code <> 0 not no-quit not interactive?
		][
			print-failed
			quit/return result-code
		]
	]
	result-code
] :nest-context

store-object: func[list [file!] file [file! string!]][
	write/append list rejoin [
		;using *nix type of path even on Windows + escaped spaces
		replace/all to-local-file file #"\" #"/"
		newline
	]
]

lib-extension: any [select [Windows %.dll Macintosh %.dylib] system/platform %.so]
exe-extension: either windows? [%.exe][%""]

has-extension?: func[file ext][ to logic! find/match/last file ext ]

add-extension: func[
	file [any-string!]
	ext  [any-string!]
	/local f
][
	unless find/match/last file ext [
		append file ext
	]
]
clear-extension: func[file ext /local s][
	if all [
		s: suffix? file
		any [none? ext s = ext]
	][ clear find/last file s ]
	file
]
replace-extension: func[file ext][
	clear-extension file none
	add-extension file ext
	file
]
add-default-extension: func [
	"Appends the extension only when the file has none"
	file [file!] ext [file!]
][
	unless suffix? file [append file ext]
	file
]

get-file-with-extensions: func[
	file [file!]
	ext  [block!]
	/in dir [file!]
	/local result
][
	;?? file
	unless dir [dir: %""]
	if exists? result: rejoin [dir file][
		return result
	]
	forall ext [
		if exists? result: rejoin [dir file ext/1][
			return result
		]
	]
	none
]

prep-needs: func[
	needs [word! block! file!]
	arch  [word! none!]
	/required
	/local tool
][
	unless block? needs [needs: reduce [needs]]
	forall needs [
		;; `siskin <tuple>` is a minimum version check, not a tool
		if all [needs/1 = 'siskin tuple? needs/2][
			if siskin-version < needs/2 [
				print-error [
					"Nest requires Siskin" needs/2
					"or newer, running" as-red siskin-version
				]
				return false
			]
			needs: next needs
			continue
		]
		;prin ["Needs:" as-green pad needs/1 12]
		either tool: apply :locate-tool [needs/1 arch required] [
			;print ["using:" as-green to-local-file tool]
		][
			;print as-red " not found!"
			if required [
				print-error ["Tool not found" as-red needs/1]
				return false
			]
		]
	]
	true
]

to-abs-dir: func[
	"Convert path to Rebol file and apply clean-path/dir on it."
	path [file! string!]
][
	clean-path/dir to-rebol-file path
]

abs-path?: func[path][#"/" =  first path]
rel-path?: func[path][#"/" <> first path]

env-paths: none 
env-paths-init: does [
	unless env-paths [
		env-paths: split get-env "PATH" either system/real-platform = 'Windows [#";"][#":"]
		forall env-paths [
			change env-paths to-abs-dir env-paths/1
		]
		new-line/all env-paths true
	]
]

locate-tool: function/with [
	tool [word! any-string!]
	arch
	/required "Return NONE if not located"
][
	print-debug ["Locating tool:" as-green tool any [arch ""]]
	tool-file: to file! tool

	switch/default tool [
		clang
		clang-cl [
			clang?: true
			add-env-path tools: %$LLVM/bin/
		]
		gcc   [
			if windows? [
				switch arch [
					x86 [ add-env-path tools: %$MINGW32/bin/ ]
					x64 [ add-env-path tools: %$MINGW64/bin/ ]
				]
				;i686-w64-mingw32-gcc.exe
			]
		]
		llvm-ar
		llvm-ranlib
		llvm-rc
		llvm-windres [
			env-paths-init
			add-env-path tools: %$LLVM/bin/
		]
		windres
		ar
		ranlib [
			env-paths-init
			if windows? [
				switch arch [
					x86 [ add-env-path tools: %$MINGW32/bin/ ]
					x64 [ add-env-path tools: %$MINGW64/bin/ ]
				]
			]
		]
		tcc [
			any [
				type: exists? tools: expand-env %$TCC
				type: exists? tools: expand-env %$TCC_HOME
			]
			if type = 'file [
				tools: first split-path tools
				return tools
			]
		]
		emcc [
			any [
				type: exists? tools: expand-env %$EMSCRIPTEN
				type: exists? tools: expand-env %$TCC_HOME
			]
		]
		android-sdk [
			if any [
				exists? android-sdk: expand-env %$ANDROID_SDK
				exists? android-sdk: expand-env %$ANDROID_HOME
				exists? android-sdk: expand-env %$ANDROID_SDK_ROOT
				exists? android-sdk: expand-env %$HOME/Android/Sdk
				exists? android-sdk: expand-env %$HOME/Library/Android/sdk
				        android-sdk: none
			][
				add-env "ANDROID_SDK" android-sdk: dirize android-sdk
				if build-tools: last wildcard join android-sdk %/build-tools/ "*/" [
					add-env "BUILD_TOOLS" build-tools
				]
				return  android-sdk
			]
		]
		android-ndk [
			if any [
				all [exists? android-ndk: expand-env %$NDK              exists? dirize android-ndk/toolchains]
				all [exists? android-ndk: expand-env %$ANDROID_NDK      exists? dirize android-ndk/toolchains]
				all [exists? android-ndk: expand-env %$ANDROID_NDK_HOME exists? dirize android-ndk/toolchains]
				             android-ndk: none
			][
				switch system/real-platform[
					windows [ add-env "OS_NAME" "windows-x86_64" ]
					linux   [ add-env "OS_NAME" "linux-x86_64"   ]
					macos   [ add-env "OS_NAME" "darwin-x86_64"  ]
				]
				add-env "ANDROID_NDK" android-ndk
				add-env         "NDK" android-ndk ; it seems to be used quite a lot in tutorials
				add-env "NDK_TOOLCHAIN" join android-ndk %toolchains/llvm/prebuilt/$OS_NAME/
				return  android-ndk
			]
		]
		msbuild [
			if all [
				tmp: first msvc/vswhere
				tmp: select tmp 'installationPath
			][
				;eval-cmd/vvv rejoin [{"} tmp {\VC\Auxiliary\Build\vcvarsall.bat" } any [arch 'x64]]
				add-env-path tmp: join to-rebol-file tmp %\MSBuild\Current\Bin\
				return tmp
			]

		]
		vswhere [
			if exists? tmp: expand-env %"${ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe" [
				return tmp
			]
		]
	][	;else..
		; make sure that we know env-paths
		env-paths-init
	]
	;?? tool ?? tools
	; searching in tools, root and PATH directories...
	foreach dir join reduce [tools root-dir] env-paths [
		unless file? dir [continue]
		if any [
			'file = exists? tool-exe:               dir/:tool-file
			'file = exists? tool-exe: add-extension dir/:tool-file %.exe
			'file = exists? tool-exe: add-extension dir/:tool-file %.cmd
			'file = exists? tool-exe: add-extension dir/:tool-file %.bat
		][
			try [add-env uppercase form to word! tool tool-exe]
			return tool-exe
		]
	]
	either required [none][tool-file]
] :nest-context

add-env-path: func[
	path [file! string!]
][
	;print-info ["add-env-path:" mold path]
	env-paths-init	
	if all [
		exists? path: to-abs-dir expand-env path
		not find env-paths path
	][	
		; adding in front of other paths so it's most likely to be used!
		insert env-paths path
		print-info ["Adding PATH:" as-green path]
		set-env "PATH" rejoin [to-local-file/no-quote path #";" get-env "PATH"]
	]
]

add-env: func [
	key [any-string! any-word!]
	value [string! file! none!]
][
	if file? value [value: to-local-file value]
	if value [value: expand-env copy value]
	if value <> get-env key [
		;print ["set.." mold key mold value]
		set-env key value
	]
	print-info [
		"Environment:"
		as-green ajoin ["${" key #"}"]
		as-cyan "is"
		as-green mold value
	]
]

valid-sign-identity?: function[sign][
	out: make string! 1000
	all [
		0 = try [call/shell/wait/output {security find-identity -v -p codesigning} out]
		find out sign
		print-info "Sign identity is valid."
		true
	]
]

prepare-dir: func[tag dir [file! string!]][
	dir: dirize dir
	unless exists? dir [
		sys/log/more 'SISKIN [tag "made dir:^[[33m" to-local-file dir]
		if error? try [make-dir/deep dir][
			print ["Cannot make directory: " mold dir]
			halt
		]
	]
	dir
]

prepare-macos-bundle: function/with [
	spec
][
	exe-name: second split-path out-file
	app-file: clean-path rejoin [spec/output exe-name %.app]
	contents-dir: app-file/Contents
	make-dir/deep resources-dir: contents-dir/Resources

	out-file: append dirize contents-dir/MacOS exe-name

	if file? ico: select spec/bundle 'icon [
		ico-type: suffix? ico
		;? ico-type
		if %.png = ico-type [
			ico-dir: rejoin [spec/temp exe-name %.iconset]
			if exists? ico-dir [try [delete-dir ico-dir]]
			make-dir/deep ico-dir
			;eval-cmd ["cp " ico ico-dir...
			;@@ TODO!!!
		]
		if %.iconset = ico-type [
			either host-macOS? [
				eval-cmd/v ["iconutil -c icns -o " resources-dir/app.icns ico]
				spec/bundle/icon: "app"
			][
				print-warn "Bundle icon from .iconset requires macOS host (iconutil)!"
			]
		]
	]

	dict: make map! 10
	dict/(@CFBundleExecutable): :exe-name

	Info.plist: {<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>}
	
	parse spec/bundle [some [
		[ quote id:        (key: @CFBundleIdentifier)      
		| quote title:     (key: @CFBundleName)  
		| quote version:   (key: @CFBundleVersion)
		| quote copyright: (key: @NSHumanReadableCopyright)
		| quote icon:      (key: @CFBundleIconFile)
		| set key set-word!
		] set val: skip ( dict/:key: :val )
		| end
		| copy val: to [set-word! | end] (
			print-warn ["Ignoring bundle specification:" as-red mold/flat :val]
		)
	]]
	foreach [key val] dict [
		append Info.plist ajoin [
			LF TAB <key>    :key </key>
			LF TAB <string> :val </string>
		]
	]
	append Info.plist {^/</dict>^/</plist>}

	write contents-dir/Info.plist probe Info.plist

] :nest-context

move-target: func [
	"Returns where `move-file` moves the src file"
	src [file!] dst [file!]
][
	either all [dir?/check dst not dir?/check src][
		;; moving a file to another directory keeping its name
		join dirize dst second split-path src
	][	dst ]
]

install-name-cmd: func [
	"Forms a command setting the install name of a dylib to @rpath/<name>"
	file [file!] name [file!]
][
	ajoin [
		"install_name_tool -id " quote-sh-arg join "@rpath/" name
		SP quote-sh-arg to-posix-file file
	]
]

fix-install-name: function/with [
	"Sets a macOS dylib's install name to @rpath/<final file name>; returns true when done"
	spec [map!] file [file!]
][
	unless all [
		host-macOS?
		%.dylib = suffix? file
		not find any [spec/lflags ""] "-install_name"  ;; user's own choice
	][return false]
	name: second split-path either file? out-file-override [
		move-target file out-file-override  ;; the name it will have after `-o`
	][	file ]
	eval-cmd/v/no-quit install-name-cmd file name
	0 = result-code
] :nest-context

move-file: function/with [src [file!] dst [file!]][
	dst: move-target src dst
	unless no-eval? [
		prepare-dir @Moving first split-path dst
		print-info ["Moving" as-green src 'to as-green dst]
		delete dst
		;; rename may fail when used across volumes (e.g. under WSL)!
		try/with [rename src dst][
			;; in that case try manual copy
			;; (will fail when src is a directory!)
			all [
				write/binary dst read/binary src
				delete src
			] 
		]
	]
	dst
] :nest-context


escape-chars: function/with [
	"Returns a copy of the string with the given chars replaced (single pass)"
	str [any-string!]
	map [map!] "char! -> replacement"
][
	unless normal: normal-chars/:map [
		normal-chars/:map: normal: complement charset keys-of map
	]
	out: make string! 10 + length? str
	parse str [any [
		p: some normal e: (append/part out p offset? p e)
		| set c: skip (append out map/:c)
	]]
	out
][
	normal-chars: #[]
]

quote-sh-arg: func [
	"Quotes a value as one sh argument"
	arg [string!]
][
	ajoin [#"'" escape-chars arg #[#"'" {'\''}] #"'"]
]

quote-cmd-arg: function [
	"Quotes a value as one argument for a batch file (cmd.exe + CRT argv rules)"
	arg [string!]
	/line "For a command line, not a batch file (% is not doubled)"
][
	out: make string! 2 + length? arg
	append out #"^""
	in-q?: true  ;; cmd's own quote state
	bs: 0        ;; pending backslashes
	foreach c arg [
		switch/default c [
			#"\"  [bs: bs + 1 append out c continue]
			#"^"" [
				append/dup out #"\" bs + 1  ;; 2n+1 backslashes = literal quote
				append out c
				in-q?: not in-q?
			]
			#"%"  [append out either line ["%"]["%%"]]
		][
			if all [not in-q? find "&|<>^^()" c] [append out #"^^"]
			append out c
		]
		bs: 0
	]
	append/dup out #"\" bs  ;; double trailing backslashes
	append out #"^""
	out
]

form-do-cmd: function [
	"Forms a command which runs a Rebol script with args (for generated projects)"
	file  [file!]
	args  [block! string! none!]
	shell [word!] "sh or cmd"
	/as product [word!] "Runner product (default: system/product)"
][
	set [to-path: quote-arg:] reduce either shell = 'sh [
		[:to-posix-file :quote-sh-arg]
	][	[:lib/to-local-file :quote-cmd-arg] ]
	args: mold/flat any [prep-do-args args copy []]
	ajoin either 'Siskin = any [product system/product] [[
		quote-arg to-path system/options/boot
		" --script " quote-arg to-path file
		" --args "   quote-arg args
	]][[
		quote-arg to-path system/options/boot
		" --do " quote-arg ajoin ["do/args " mold file #" " args]
	]]
]

form-sh-pre-build: function [
	"Forms pre-build commands as a sh script (used by make and xcode emitters)"
	spec [map!]
	code [block!]
][
	result: make string! 1000
	emit-reset spec/root
	append result rejoin [
		{#!/bin/sh^/}
		{echo Prebuilding...^/}
		{cd } quote-sh-arg to-posix-file spec/root
	]
	parse code [any [
		'do [
			set val: file! set args: [block! | string! | none! | none] (
				append append result lf form-do-cmd val args 'sh
			)
			| set val: block! (warn-do-code val)
		]
		| 'pushd set val: file! (
			append append result "^/cd " quote-sh-arg to-posix-file emit-pushd val
		)
		| 'popd (
			append append result "^/cd " quote-sh-arg to-posix-file emit-popd
		)
		| 'cmd set dir: [file! | none!] set val: string! (
			if dir [
				dir: emit-pushd dir
				append append result "^/mkdir -p " quote-sh-arg to-posix-file dir
				append append result "^/cd "       quote-sh-arg to-posix-file dir
			]
			foreach line split expand-env copy val lf [
				line: trim/head/tail line
				unless empty? line [append append result lf line]
			]
			if dir [append append result "^/cd " quote-sh-arg to-posix-file emit-popd]
		)
		| 'call set val: file! (
			append append result "^/sh " quote-sh-arg to-posix-file val
		)
		| p: skip (
			q: next-pre-build-cmd p
			print-warn ["Ignoring pre-build command:" mold/flat copy/part p q]
		) :q
	]]
	result
]

write-sh-pre-build: function [
	"Writes the pre-build sh script of a generated project; returns its file"
	spec [map!]
	dir  [file!] "Output directory"
][
	file: join dir %pre-build.sh
	write file form-sh-pre-build spec any [spec/pre-build []]
	sys/log/more 'SISKIN ["Generated:^[[33m" to-local-file file]
	unless host-windows? [eval-cmd/v/force [{chmod +x } to-local-file file]]
	file
]

locate-resource-compiler: func [
	"Returns [kind tool] of the resource compiler to use"
	spec [map!]
	/local tool
][
	reduce either/only all [
		find [clang clang-cl] spec/compiler
		tool: locate-tool/required 'llvm-rc spec/arch
	][
		'llvm-rc tool
	][
		'windres locate-tool 'windres spec/arch
	]
]

resource-object: func [
	"Returns the file a resource compiles to"
	spec [map!]
	kind [word!]
][
	rejoin [
		spec/objects
		second split-path spec/resource
		either kind = 'llvm-rc [%.res][%.o]
	]
]

form-resource-cmd: func [
	"Forms the command which compiles the spec's resource"
	spec   [map!]
	kind   [word!]
	tool   [file!]
	target [file!]
][
	ajoin either/only kind = 'llvm-rc [
		to-local-file tool #" "
		any [spec/rflags ""] #" "
		"/FO " to-local-file target #" "
		to-local-file spec/resource
	][
		to-local-file tool #" "
		any [spec/rflags ""] #" "
		to-local-file spec/resource
		" -O coff -o " to-local-file target
	]
]