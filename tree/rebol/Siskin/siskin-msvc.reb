Rebol [
	Title:  "Siskin Builder - Visual Studio project generator"
	name: msvc
	type: module
]

siskin: none

;-- variables:
ARCH:
PLATFORM:   
PLATFORM-X:
PROJECT-TYPE-GUID:
PROJECT-GUID:
PROJECT-NAME:
SUBSYSTEM:
LIBRARY-PATH:
INCLUDE-PATH:
ADDITIONAL-DEPENDENCIES:
CONFIGURATION:
CONFIGURATION-TYPE:
PROJECT-FILES:
PROJECT-DEFINES:
PRE-BUILD-EVENT:
POST-BUILD-EVENT:
RESOURCE-ITEM:
MSVC-PATH:
TOOLSET-VERSION:
STACK-SIZE:
ADDITIONAL_OPTIONS:
ADDITIONAL_OPTIONS_DEBUG:
TARGET-PROPS:
C-SETTINGS:
C-SETTINGS-DEBUG:
OPTIMIZATION:
DEBUG-FORMAT:
none


to-windows-file: either system/platform = 'windows [
	:to-local-file
][
	func[path [file! string!]][
		path: to-local-file path
		replace/all path #"/" #"\"
		if #"\" = path/1 [
			insert next remove path #":"
		]
		path
	]
]

make-guid: func[/from name /local id] [
	id: enbase (checksum/with to-binary form any [name now/precise] 'md5 "Siskin") 16
	insert at id 9 "-"
	insert at id 14 "-"
	insert at id 19 "-"
	insert at id 24 "-"
	id
]
prepare-dir: func[dir [file! string!]][
	clean-path siskin/prepare-dir 'MSVC dir
]
write-file: func[file [file! block!] data][
	if block? file [file: rejoin file]
	try/with [
		write file data
		sys/log/more 'SISKIN ["MSVC Generated:^[[33m" to-local-file file]
	][	sys/log/error 'SISKIN system/state/last-error ]
	file
]

escape-msbuild: func [
	"Escapes a command or value for MSBuild metadata in XML"
	str [string!]
][
	siskin/escape-chars str #[
		#"%" "%25" #"$" "%24" #"@" "%40" #";" "%3B"
		#"&" "&amp;" #"<" "&lt;" #">" "&gt;"
	]
]

cd-cmd: func [
	"Forms a cmd.exe command changing the current dir"
	dir [file!]
][
	ajoin [{CD /D "} replace/all to-windows-file dir "%" "%%" {"}]
]

mkdir-cmd: func [
	"Forms a cmd.exe command creating a dir (with parents) when missing"
	dir [file!]
	/local d
][
	d: replace/all to-windows-file dir "%" "%%"
	ajoin [{IF NOT EXIST "} d {" MKDIR "} d {"}]
]

form-path: func [
	"Forms a Windows path for a .vcxproj value (MSBuild + XML escaped)"
	path [file! string!]
][
	escape-msbuild to-windows-file path
]

form-define: func ["Forms a define for PreprocessorDefinitions" def][
	escape-msbuild form def
]

target-props: func [
	"Returns the project base name and MSBuild target properties for a product name"
	name [file!]
	type [string!] "ConfigurationType"
	/local ext base
][
	either all [
		type = "DynamicLibrary"
		ext: suffix? name
	][
		base: copy/part name find/last name ext
		reduce [base ajoin [
			"^/^-<TargetName>" escape-msbuild form base "</TargetName>"
			"^/^-<TargetExt>"  escape-msbuild form ext  "</TargetExt>"
		]]
	][	reduce [name ""] ]
]

release-only-option?: func [
	"Returns true for a native cl/link option not usable in Debug (breaks Edit and Continue/Hot Reload)"
	opt [string!]
][
	parse/case opt [
		  "/O" to end             ;; cl optimizations (/O1, /O2, /Ox, /Ob2..) and link /OPT:REF, /OPT:ICF
		| "/GL" end               ;; whole program optimization
		| "/LTCG" to end          ;; link-time code generation
		| "/INCREMENTAL:NO" end
		| "/DEBUG:NONE" end
	]
]

form-additional-options: func [
	"Forms AdditionalOptions ClCompile metadata (none when no options)"
	opts [string!]
][
	unless empty? opts [
		ajoin ["^/^-  <AdditionalOptions>" escape-msbuild opts "%(AdditionalOptions)</AdditionalOptions>"]
	]
]

;; GCC/Clang -std values -> MSBuild LanguageStandard (MSVC's minimum is C++14)
cpp-standards: #[
	"c++98" "stdcpp14"  "c++03" "stdcpp14"  "c++0x" "stdcpp14"  "c++11" "stdcpp14"
	"c++1y" "stdcpp14"  "c++14" "stdcpp14"
	"c++1z" "stdcpp17"  "c++17" "stdcpp17"
	"c++2a" "stdcpp20"  "c++20" "stdcpp20"
	"c++2b" "stdcpplatest"  "c++23" "stdcpplatest"
	"c++2c" "stdcpplatest"  "c++26" "stdcpplatest"  "c++latest" "stdcpplatest"
]

form-cpp-settings: func [
	"Converts cppflags to ClCompile item metadata (used only for C++ files)"
	flags [string! none!]
	/local std opts rel v
][
	std: none
	opts: copy ""
	rel:  copy "" ;; optimizations (used only in Release)
	foreach f siskin/split-flags flags [
		case [
			parse f [["-std=" | "/std:"] copy v to end][
				replace v "gnu++" "c++"
				unless std: cpp-standards/:v [
					siskin/print-warn ["Unsupported C++ standard for MSVC:" f]
				]
			]
			#"/" = first f [ ;; native cl option
				append append either release-only-option? f [rel][opts] f SP
			]
			'else [siskin/print-warn ["Ignoring cppflag on MSVC:" f]]
		]
	]
	ajoin [
		if std [ajoin ["<LanguageStandard>" std "</LanguageStandard>"]]
		unless empty? opts [
			ajoin ["<AdditionalOptions>" escape-msbuild opts "%(AdditionalOptions)</AdditionalOptions>"]
		]
		unless empty? rel [
			ajoin [
				{<AdditionalOptions Condition="'$(Configuration)'=='Release'">}
				escape-msbuild rel "%(AdditionalOptions)</AdditionalOptions>"
			]
		]
	]
]

;; GCC/Clang -std values -> MSBuild LanguageStandard_C (none = MSVC default)
c-standards: #[
	"c11" "stdc11"  "c1x" "stdc11"  "iso9899:2011" "stdc11"
	"c17" "stdc17"  "c18" "stdc17"  "iso9899:2017" "stdc17"  "iso9899:2018" "stdc17"
	"c2x" "stdclatest"  "c23" "stdclatest"  "c2y" "stdclatest"  "clatest" "stdclatest"
]

form-c-settings: func [
	"Converts cflags to ClCompile settings; returns [release-settings release-optimization debug-settings]"
	flags [string! none!]
	/local std opt opts dbg v
][
	std: none
	opt: "Full"
	opts: copy ""
	dbg:  copy "" ;; native options without optimizations (for Debug)
	foreach f siskin/split-flags flags [
		case [
			parse f [["-std=" | "/std:"] copy v to end][
				replace v "gnu" "c"
				unless std: c-standards/:v [
					siskin/print-warn ["Using MSVC's default C standard for:" f]
				]
			]
			parse f ["-O" copy v to end][
				opt: switch/default v [
					"0"                [ "Disabled" ]
					"1" "s" "z"        [ "MinSpace" ]
					"" "2" "3" "fast"  [ "MaxSpeed" ]
				][
					siskin/print-warn ["Ignoring optimization on MSVC:" f]
					opt
				]
			]
			find ["-m32" "-m64"] f [] ;; handled by `arch`
			#"/" = first f [ ;; native cl option
				append append opts f SP
				unless release-only-option? f [append append dbg f SP]
			]
			'else [siskin/print-warn ["Ignoring cflag on MSVC:" f]]
		]
	]
	if std [std: ajoin ["^/^-  <LanguageStandard_C>" std "</LanguageStandard_C>"]]
	reduce [
		ajoin [std form-additional-options opts]
		opt
		ajoin [std form-additional-options dbg]
	]
]

;; link flags the generator handles elsewhere (subsystem, project type, strip)
handled-link-flags: ["-mwindows" "-mconsole" "-shared" "-archive-only" "-s" "-strip-all"]

form-link-settings: func [
	"Converts lflags to MSVC linker settings; returns [release-options libraries library-dirs debug-options]"
	lflags [string! none!]
	cflags [string! none!] "Compile flags (also present in lflags) are skipped"
	/local opts dbg libs dirs cfs v add
][
	opts: copy ""
	dbg:  copy "" ;; options without optimizations (for Debug)
	libs: copy []
	dirs: copy []
	add: func [o][
		append append opts o SP
		unless release-only-option? o [append append dbg o SP]
	]
	cfs: siskin/split-flags cflags
	foreach f siskin/split-flags lflags [
		case [
			any [find handled-link-flags f  find cfs f] [] ;; nothing to do
			#"/" = first f [add f]                         ;; native link option
			parse f ["-Wl," copy v to end][
				foreach a split v #"," [
					either #"/" = first a [add a][
						siskin/print-warn ["Ignoring linker option on MSVC:" a]
					]
				]
			]
			parse/case f ["-l" copy v to end][
				unless find ["m" "c"] v [ ;; part of the MSVC CRT
					unless parse v [thru ".lib" end][append v ".lib"]
					append libs v
				]
			]
			parse/case f ["-L" copy v to end][append dirs to-rebol-file v]
			'else [siskin/print-warn ["Ignoring lflag on MSVC:" f]]
		]
	]
	reduce [escape-msbuild opts libs dirs escape-msbuild dbg]
]

form-cl-item: func [
	"Forms a ClCompile item; C++ files get the C++ only settings"
	file [file!]   "Path relative to the project"
	cpp  [string!] "Result of form-cpp-settings"
][
	ajoin either all [
		not empty? cpp
		find siskin/cpp-extensions suffix? file
	][	[{    <ClCompile Include="} form-path file {">} cpp {</ClCompile>^/}]
	][	[{    <ClCompile Include="} form-path file {" />^/}] ]
]

form-pre-post-build: func [
	code [block!]
	base [file!] "Dir the script starts in"
	/local val args siskin result dir line add p q
][
	siskin: system/modules/siskin
	siskin/emit-reset base
	result: make string! 1024
	add: func [cmd [string!]][append append result crlf escape-msbuild cmd]
	append result "^/^-  <Command>cd .."

	parse code [any [
		'do [
			set val file! set args [block! | string! | none! | none] (
				add siskin/form-do-cmd val args 'cmd
			)
			| set val block! (siskin/warn-do-code val)
		]
		| 'Rebol2 set val string! (
			val: trim/lines copy val
			replace/all val "#[LIB]" form siskin/lib-extension
			replace/all val "#[EXE]" form siskin/exe-extension
			add ajoin [
				siskin/quote-cmd-arg to-windows-file any [siskin/get-env-file "REBOL2" %rebol2]
				" -csw " siskin/quote-cmd-arg val
			]
		)
		| 'python set val file! (
			add ajoin ["python " siskin/quote-cmd-arg to-windows-file val]
		)
		| 'call set val file! (
			add ajoin ["CALL " siskin/quote-cmd-arg to-windows-file val]
		)
		| 'cmd set dir [file! | none!] set val string! (
			if dir [
				dir: siskin/emit-pushd dir
				add mkdir-cmd dir
				add cd-cmd dir
			]
			foreach line split siskin/expand-env copy val lf [
				line: trim/head/tail line
				unless empty? line [add line]
			]
			if dir [add cd-cmd siskin/emit-popd]
		)
		| 'pushd set val file! (add cd-cmd siskin/emit-pushd val)
		| 'popd                (add cd-cmd siskin/emit-popd)
		| p: skip (
			q: siskin/next-pre-build-cmd p
			siskin/print-warn ["Ignoring pre-build command:" mold/flat copy/part p q]
		) :q
	]]
	append result "^/^-  </Command>^/^-"
	result
]

vswhere: function[][
	vswhere: siskin/locate-tool 'vswhere none
	;?? vswhere
	versions: copy []
	if exists? vswhere [
		output: make string! 1000
		try/with [
			call/wait/shell/output to-local-file vswhere output
			;probe output
			append output "^M^/"
			parse output [
				thru "^M^/^M^/"
				any [copy ver: thru "^M^/^M^/" (append versions construct ver)]
			]
			;probe construct output
		][
			siskin/print-error ["Failed to call:" as-red vswhere]
			siskin/print-error system/state/last-error
		]
	]
	forall versions [
		either all [
			p: select versions/1 'installationPath
			v: select versions/1 'installationVersion
		][ siskin/print-more ["MSVC available:^[[0;32m" pad v 16 "at" p]
		][ remove versions/1 ]
	]
	; use the latest version if possible..
	try [sort/compare versions func[a b][a/installationVersion > b/installationVersion]]
	versions
]

make-project: func[
	spec   [map!]
	;dir    [file! string!]
	/guid
		id [string!] "Visual studio project type GUID"
	/debug? "Force DEBUG build."
	/local
		name tmp output dir dir-vs dir-bin defines includes rel-file
		filters items ver lib-paths cpp link
][
	unless siskin [siskin: system/modules/siskin]
	output: make string! 30000

	unless spec/arch [spec/arch: system/build/arch]

	; check for available VS versions
	ver: vswhere
	MSVC-PATH: any [
		all [object? first ver select ver/1 'installationPath]
		"c:\Program Files\Microsoft Visual Studio\2022\Community"
		"c:\Program Files (x86)\Microsoft Visual Studio\2017\Community"
	]

	CONFIGURATION: either debug? ["Debug"]["Release"]

	siskin/print-info ["MSVC path:" as-green MSVC-PATH]

	if not exists? to-rebol-file MSVC-PATH [
		siskin/print-error "MSVC path not found!"
		quit/return 2
	]
	

	TOOLSET-VERSION: any [
		all [find MSVC-PATH "\2022\" "v143"]
		all [find MSVC-PATH "\2019\" "v142"]
		all [find MSVC-PATH "\2017\" "v141"]
		all [find MSVC-PATH "\2015\" "v140"]
		"$(DefaultPlatformToolset)"
	]
	siskin/print-info ["MSVC platform toolset:" as-green TOOLSET-VERSION]

	dir-bin: prepare-dir any [spec/out-dir %.]
	dir-vs:  prepare-dir %msvc

	if name: spec/name [
		set [dir name] split-path name
		if all [dir-bin dir <> %./][append dir-bin dir]
	]

	STACK-SIZE: any [spec/stack-size ""]
	;; Release and Debug configurations are both in the project, so their options must differ
	ADDITIONAL_OPTIONS:       copy ""
	ADDITIONAL_OPTIONS_DEBUG: copy ""
	if spec/strip [append ADDITIONAL_OPTIONS "/DEBUG:NONE "]
	if debug? [append ADDITIONAL_OPTIONS_DEBUG "/VERBOSE:LIB "]
	
	try [
		; this part is a little bit hackish!
		; it's for being able to use specification done for not MSVC compiler
		replace name tmp: join "-" spec/compiler "-vs"
		if block? spec/shared [
			foreach file spec/shared [
				if file? file [
					replace file tmp "-vs"
					replace file %.dll %.lib ; not much safe, but good for now
				]
			]
		]
		spec/compiler: 'cl
		spec/name: name

		;-- collect CONFIGURATION-TYPE                                              
		CONFIGURATION-TYPE: either any [
			find spec/lflags "-shared "
		][
			either find spec/lflags "-archive-only " ["StaticLibrary"]["DynamicLibrary"]
		][
			"Application"
		]	
		set [name TARGET-PROPS] target-props name CONFIGURATION-TYPE
	]
	siskin/add-env "NEST_SPEC" save dir-vs/(join name %.reb) spec 

	;-- compose .sln file                                                       

	PROJECT-GUID: make-guid/from name
	PROJECT-NAME: name
	PROJECT-TYPE-GUID: any [id make-guid/from "Siskin Visual Studio Project"]
	PLATFORM:   any [select [x64 "x64" arm64 "ARM64"] spec/arch "Win32"]
	PLATFORM-X: any [select [x64 "x64" arm64 "ARM64"] spec/arch "x86"]
	ARCH: either all [spec/arch = 'arm64 system/build/arch <> 'arm64][
		"x64_arm64"
	][ PLATFORM-X ]
	SUBSYSTEM:  either find spec/lflags "-mwindows" ["Windows"]["Console"]

	reword/escape/into sln self [#"#" #"#"] output
	write-file [dir-vs name %.sln] output

	;-- collect ADDITIONAL-DEPENDENCIES                                         
	link: form-link-settings spec/lflags spec/cflags
	append ADDITIONAL_OPTIONS       link/1
	append ADDITIONAL_OPTIONS_DEBUG link/4
	lib-paths: copy link/3
	clear output
	foreach lib join spec/libraries spec/shared [
		either dir? lib [
			append lib-paths lib
		][
		lib: split-path lib
			append lib-paths lib/1
			if lib/2 [
				unless parse lib/2 [thru ".lib" end][
					append lib/2 ".lib"
				]
				append append output escape-msbuild form lib/2
				either parse lib/2 [thru ".lib" end][";"][".lib;"]
			]
		]
	]
	foreach lib link/2 [append append output escape-msbuild lib #";"]
	ADDITIONAL-DEPENDENCIES: copy output
	LIBRARY-PATH: copy ""
	foreach path unique lib-paths [
		path: siskin/expand-env copy path
		if #"/" <> first path [insert path %../] 
		append append LIBRARY-PATH form-path path #";"
	]

	;-- collect RESOURCE-ITEM                                                   
	RESOURCE-ITEM: either file? spec/resource [
		if #"/" <> first spec/resource [ insert spec/resource spec/root ]
		rejoin [
		{  <ItemGroup>^/}
		{    <ResourceCompile Include="}
			form-path siskin/get-relative-path spec/resource dir-vs {" />^/}
		{  </ItemGroup>}
		]
	][""]

	;-- collect PROJECT-FILES                                                   
	clear output
	cpp: form-cpp-settings spec/cppflags
	filters: copy [] ; used later
	items:   copy []
	foreach file join spec/files spec/assembly [
		;file: siskin/get-file-with-extensions file [%.c %.cpp %.cc %.m %.S %.s %.sx]
		file: siskin/expand-env copy file
		rel-file: siskin/get-relative-path file dir-vs
		dir: first split-path rel-file
		parse dir [remove any %../]    ; get directory name without .. (used in gui as names of folders)
		take/last dir                  ; undirize
		append filters dir             ; remember current name
		repend items [rel-file dir]    ; and store link between file and this dir name
		;include all directories in the path..
		while [not find [%./ %../] dir: first split-path dir][
			if #"/" = last dir [take/last dir]
			append filters dir
		]
		
		append output form-cl-item rel-file cpp
	]
	PROJECT-FILES: copy output

	;-- collect C-SETTINGS, OPTIMIZATION and C-SETTINGS-DEBUG
	set [C-SETTINGS OPTIMIZATION C-SETTINGS-DEBUG] form-c-settings spec/cflags
	;; Edit and Continue (needed by Hot Reload) is available only for x86 and x64
	DEBUG-FORMAT: either spec/arch = 'arm64 ["ProgramDatabase"]["EditAndContinue"]

	;-- collect PROJECT-DEFINES                                                 
	clear output
	foreach def any [spec/defines []] [
		append append output form-define def #";"
	]
	PROJECT-DEFINES: copy output

	;-- collect INCLUDE-PATH                                                    
	clear output
	foreach inc spec/includes [
		inc: siskin/expand-env copy inc
		inc: clean-path/only inc
		if #"/" <> first inc [ insert inc %../ ]
		append append output form-path inc #";"
	]
	INCLUDE-PATH: copy output

	;-- and...
	PRE-BUILD-EVENT: form-pre-post-build spec/pre-build first split-path dir-vs
	;@@ TODO: post actions..
	POST-BUILD-EVENT: copy "" ;form-pre-post-build spec/post-build

;	siskin/print-info [as-green "MSVC Name:  " as-yellow name]
;	siskin/print-info [as-green "MSVC Bin:   " as-yellow dir-bin]
;	siskin/print-info [as-green "MSVC Libs:  " as-yellow AdditionalDependencies]

	clear output
	reword/escape/into vcxproj self [#"#" #"#"] output
	write-file [dir-vs name %.vcxproj] output

	filters: unique filters
	new-line/all filters true
	;probe sort filters

	vcxproj.filters: copy {<?xml version="1.0" encoding="utf-8"?>
<Project ToolsVersion="4.0" xmlns="http://schemas.microsoft.com/developer/msbuild/2003">
  <ItemGroup>}

	foreach filter filters [
		append vcxproj.filters rejoin [{
	<Filter Include="} form-path filter {">
	  <UniqueIdentifier>^{} make-guid/from filter {^}</UniqueIdentifier>
	</Filter>}]
	]

	append vcxproj.filters {^/  </ItemGroup>^/  <ItemGroup>}
	foreach [item dir] items [
		;print [mold item mold dir]
		append vcxproj.filters rejoin [{^/    <ClCompile Include="} form-path item {">}]
		if all [dir <> %. find filters dir] [
			append vcxproj.filters rejoin [{<Filter>} form-path dir {</Filter>}]
		]
		append vcxproj.filters {</ClCompile>}
	]

	append vcxproj.filters {^/  </ItemGroup>^/</Project>}


	write-file [dir-vs name %.vcxproj.filters] vcxproj.filters


	clear output
	reword/escape/into build-vs self [#"#" #"#"] output
	output: write-file [dir-vs %build- name either debug? [%-debug.bat][%-release.bat]] output

	siskin/print-info {^[[1;35mMSVC Done^[[m}
	output
]

sln: {Microsoft Visual Studio Solution File, Format Version 12.00
# Visual Studio 15
VisualStudioVersion = 15.0.26730.12
MinimumVisualStudioVersion = 10.0.40219.1
Project("{#PROJECT-TYPE-GUID#}") = "#PROJECT-NAME#", "#PROJECT-NAME#.vcxproj", "{#PROJECT-GUID#}"
EndProject
Global
	GlobalSection(SolutionConfigurationPlatforms) = preSolution
		Release|#PLATFORM-X# = Release|#PLATFORM-X#
		Debug|#PLATFORM-X# = Debug|#PLATFORM-X#
	EndGlobalSection
	GlobalSection(ProjectConfigurationPlatforms) = postSolution
		{#PROJECT-GUID#}.Release|#PLATFORM-X#.ActiveCfg = Release|#PLATFORM#
		{#PROJECT-GUID#}.Release|#PLATFORM-X#.Build.0 = Release|#PLATFORM#
		{#PROJECT-GUID#}.Debug|#PLATFORM-X#.ActiveCfg = Debug|#PLATFORM#
		{#PROJECT-GUID#}.Debug|#PLATFORM-X#.Build.0 = Debug|#PLATFORM#
	EndGlobalSection
	GlobalSection(SolutionProperties) = preSolution
		HideSolutionNode = FALSE
	EndGlobalSection
EndGlobal
}

vcxproj: {<?xml version="1.0" encoding="utf-8"?>
<Project DefaultTargets="Build" ToolsVersion="15.0" xmlns="http://schemas.microsoft.com/developer/msbuild/2003">
  <ItemGroup Label="ProjectConfigurations">
	<ProjectConfiguration Include="Debug|#PLATFORM#">
	  <Configuration>Debug</Configuration>
	  <Platform>#PLATFORM#</Platform>
	</ProjectConfiguration>
	<ProjectConfiguration Include="Release|#PLATFORM#">
	  <Configuration>Release</Configuration>
	  <Platform>#PLATFORM#</Platform>
	</ProjectConfiguration>
  </ItemGroup>
  <PropertyGroup Label="Globals">
	<VCProjectVersion>15.0</VCProjectVersion>
	<ProjectGuid>{#PROJECT-GUID#}</ProjectGuid>
	<ProjectName>#PROJECT-NAME#</ProjectName>
	<IntDir>$(Configuration)-$(Platform)\tmp\$(ProjectName).dir\</IntDir>
    <OutDir>$(SolutionDir)$(Configuration)-$(Platform)\</OutDir>
  </PropertyGroup>
  <Import Project="$(VCTargetsPath)\Microsoft.Cpp.Default.props" />

  <PropertyGroup Condition="'$(WindowsTargetPlatformVersion)'==''">
    <!-- Latest Target Version property -->
    <LatestTargetPlatformVersion>$([Microsoft.Build.Utilities.ToolLocationHelper]::GetLatestSDKTargetPlatformVersion('Windows', '10.0'))</LatestTargetPlatformVersion>
    <WindowsTargetPlatformVersion Condition="'$(WindowsTargetPlatformVersion)' == ''">$(LatestTargetPlatformVersion)</WindowsTargetPlatformVersion>
    <TargetPlatformVersion>$(WindowsTargetPlatformVersion)</TargetPlatformVersion>
  </PropertyGroup>

  <PropertyGroup Condition="'$(Configuration)|$(Platform)'=='Debug|#PLATFORM#'" Label="Configuration">
	<ConfigurationType>#CONFIGURATION-TYPE#</ConfigurationType>
	<UseDebugLibraries>true</UseDebugLibraries>
	<PlatformToolset>#TOOLSET-VERSION#</PlatformToolset>
	<CharacterSet>Unicode</CharacterSet>
  </PropertyGroup>
  <PropertyGroup Condition="'$(Configuration)|$(Platform)'=='Release|#PLATFORM#'" Label="Configuration">
	<ConfigurationType>#CONFIGURATION-TYPE#</ConfigurationType>
	<UseDebugLibraries>false</UseDebugLibraries>
	<PlatformToolset>#TOOLSET-VERSION#</PlatformToolset>
	<WholeProgramOptimization>false</WholeProgramOptimization>
	<CharacterSet>Unicode</CharacterSet>
  </PropertyGroup>

  <Import Project="$(VCTargetsPath)\Microsoft.Cpp.props" />
  <ImportGroup Label="ExtensionSettings">
  </ImportGroup>
  <ImportGroup Label="Shared">
  </ImportGroup>
  <ImportGroup Label="PropertySheets" Condition="'$(Configuration)|$(Platform)'=='Debug|#PLATFORM#'">
	<Import Project="$(UserRootDir)\Microsoft.Cpp.$(Platform).user.props" Condition="exists('$(UserRootDir)\Microsoft.Cpp.$(Platform).user.props')" Label="LocalAppDataPlatform" />
  </ImportGroup>
  <ImportGroup Label="PropertySheets" Condition="'$(Configuration)|$(Platform)'=='Release|#PLATFORM#'">
	<Import Project="$(UserRootDir)\Microsoft.Cpp.$(Platform).user.props" Condition="exists('$(UserRootDir)\Microsoft.Cpp.$(Platform).user.props')" Label="LocalAppDataPlatform" />
  </ImportGroup>
  <PropertyGroup Label="UserMacros" />
  <PropertyGroup Condition="'$(Configuration)|$(Platform)'=='Debug|#PLATFORM#'">
	<IncludePath>#INCLUDE-PATH#$(IncludePath)</IncludePath>
	<LibraryPath>#LIBRARY-PATH#$(LibraryPath);$(SolutionDir)$(Configuration)-$(Platform)\</LibraryPath>
	<SourcePath>$(SourcePath)</SourcePath>#TARGET-PROPS#
	<LinkIncremental>true</LinkIncremental>
  </PropertyGroup>
  <PropertyGroup Condition="'$(Configuration)|$(Platform)'=='Release|#PLATFORM#'">
	<IncludePath>#INCLUDE-PATH#;$(IncludePath)</IncludePath>
	<LibraryPath>#LIBRARY-PATH#$(LibraryPath);$(SolutionDir)$(Configuration)-$(Platform)\</LibraryPath>
	<SourcePath>$(SourcePath)</SourcePath>#TARGET-PROPS#
  </PropertyGroup>

  <ItemDefinitionGroup Condition="'$(Configuration)|$(Platform)'=='Debug|#PLATFORM#'">
	<ClCompile>
	  <WarningLevel>Level3</WarningLevel>
	  <Optimization>Disabled</Optimization>
	  <DebugInformationFormat>#DEBUG-FORMAT#</DebugInformationFormat>
	  <SDLCheck>true</SDLCheck>
	  <MultiProcessorCompilation>true</MultiProcessorCompilation>
	  <PreprocessorDefinitions>#PROJECT-DEFINES#%(PreprocessorDefinitions)</PreprocessorDefinitions>#C-SETTINGS-DEBUG#
	</ClCompile>
	<Link>
	  <GenerateDebugInformation>true</GenerateDebugInformation>
	  <AdditionalDependencies>#ADDITIONAL-DEPENDENCIES#%(AdditionalDependencies)</AdditionalDependencies>
	  <SubSystem>#SUBSYSTEM#</SubSystem>
	  <StackReserveSize>#STACK-SIZE#</StackReserveSize>
	  <AdditionalOptions>#ADDITIONAL_OPTIONS_DEBUG# %(AdditionalOptions)</AdditionalOptions>
	</Link>
	<PreBuildEvent>#PRE-BUILD-EVENT#</PreBuildEvent>
	<PostBuildEvent>#POST-BUILD-EVENT#</PostBuildEvent>
  </ItemDefinitionGroup>

  <ItemDefinitionGroup Condition="'$(Configuration)|$(Platform)'=='Release|#PLATFORM#'">
	<ClCompile>
	  <WarningLevel>Level3</WarningLevel>
	  <Optimization>#OPTIMIZATION#</Optimization>
	  <FunctionLevelLinking>true</FunctionLevelLinking>
	  <IntrinsicFunctions>false</IntrinsicFunctions>
	  <SDLCheck>true</SDLCheck>
	    <MultiProcessorCompilation>true</MultiProcessorCompilation>
	    <DebugInformationFormat>None</DebugInformationFormat>
	  <PreprocessorDefinitions>#PROJECT-DEFINES#%(PreprocessorDefinitions)</PreprocessorDefinitions>#C-SETTINGS#
	  <WholeProgramOptimization>true</WholeProgramOptimization>
	</ClCompile>
	<Link>
	  <EnableCOMDATFolding>true</EnableCOMDATFolding>
	  <OptimizeReferences>true</OptimizeReferences>
	  <AdditionalDependencies>#ADDITIONAL-DEPENDENCIES#%(AdditionalDependencies)</AdditionalDependencies>
	  <SubSystem>#SUBSYSTEM#</SubSystem>
	  <StackReserveSize>#STACK-SIZE#</StackReserveSize>
	  <LinkIncremental>false</LinkIncremental>
	  <LinkTimeCodeGeneration>UseLinkTimeCodeGeneration</LinkTimeCodeGeneration>
	  <GenerateDebugInformation>false</GenerateDebugInformation>
	  <AdditionalOptions>#ADDITIONAL_OPTIONS# %(AdditionalOptions)</AdditionalOptions>
	</Link>
	<PreBuildEvent>#PRE-BUILD-EVENT#</PreBuildEvent>
	<PostBuildEvent>#POST-BUILD-EVENT#</PostBuildEvent>
  </ItemDefinitionGroup>
  <ItemGroup>
#PROJECT-FILES#
  </ItemGroup>
#RESOURCE-ITEM#
  <Import Project="$(VCTargetsPath)\Microsoft.Cpp.targets" />
  <ImportGroup Label="ExtensionTargets">
  </ImportGroup>
</Project>}

vcxproj.filters: {<?xml version="1.0" encoding="utf-8"?>
<Project ToolsVersion="4.0" xmlns="http://schemas.microsoft.com/developer/msbuild/2003">
  <ItemGroup>
	<Filter Include="Source Files">
	  <UniqueIdentifier>{4FC737F1-C7A5-4376-A066-2A32D752A2FF}</UniqueIdentifier>
	  <Extensions>cpp;c;cc;cxx;def;odl;idl;hpj;bat;asm;asmx</Extensions>
	</Filter>
	<Filter Include="Header Files">
	  <UniqueIdentifier>{93995380-89BD-4b04-88EB-625FBE52EBFB}</UniqueIdentifier>
	  <Extensions>h;hh;hpp;hxx;hm;inl;inc;xsd</Extensions>
	</Filter>
	<Filter Include="Resource Files">
	  <UniqueIdentifier>{67DA6AB6-F800-4c08-8B7A-83BB121AAD01}</UniqueIdentifier>
	  <Extensions>rc;ico;cur;bmp;dlg;rc2;rct;bin;rgs;gif;jpg;jpeg;jpe;resx;tiff;tif;png;wav;mfcribbon-ms</Extensions>
	</Filter>
  </ItemGroup>
</Project>}

build-vs: {@echo off
call "#MSVC-PATH#\VC\Auxiliary\Build\vcvarsall.bat" #ARCH#
cd %~dp0
msbuild "#PROJECT-NAME#.sln" /p:Configuration=#CONFIGURATION# /p:Platform="#PLATFORM-X#"
cd %~dp0
}

;vs/make-project "Siskin-SDL" %Projects/Siskin-SDL/