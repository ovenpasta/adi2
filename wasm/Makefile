#  WebAssembly build of adi2 examples.
#
#  Pipeline: gprbuild (GNAT-LLVM, wasm32, EH runtime) compiles + binds the
#  Ada closure of one example into obj/<example>/; plutosvg/plutovg C is
#  compiled once with emcc into obj/plutosvg/; emcc links everything with
#  the static SDL3 wasm libs into build/<example>.html/.js/.wasm.
#
#    alr exec -- make EXAMPLE=label_example SDL3_ROOT=...
#    make serve            # http://localhost:8000/label_example.html
#
#  Prerequisites (README.md):
#    - the gnat_llvm Alire toolchain, which alire.toml here depends on:
#      alr exec provides GNAT_LLVM_PREFIX and puts its compilers on PATH
#    - SDL3 / SDL3_ttf / SDL3_image wasm prefixes under SDL3_ROOT
#    - Emscripten (emsdk) with emcc on PATH
#
#  The desktop build (../adi.gpr, alr) is completely independent of this.

.DEFAULT_GOAL := all

EXAMPLE ?= label_example
#  callbacks: SDL main callbacks — the normal, portable mode. Runs in
#  every browser; application state must live at package level (main's
#  stack is gone after startup).
#  blocking: runs the desktop examples verbatim — native Adi.App loop
#  suspended via JSPI, so example locals and nested callbacks survive.
#  Needs a JSPI-capable browser. Default here only because the
#  showcase reuses desktop example code unchanged.
LOOP ?= blocking

#  Set by the gnat_llvm Alire toolchain under alr exec, along with its
#  compilers on PATH. Named rather than excluded, so a mistyped goal
#  reaches make and is reported as one instead of as a missing toolchain.
TOOLCHAIN_GOALS := all showcase dist ada-objs
ifneq ($(filter $(TOOLCHAIN_GOALS),$(or $(MAKECMDGOALS),$(.DEFAULT_GOAL))),)
ifndef GNAT_LLVM_PREFIX
$(error GNAT_LLVM_PREFIX is not set. Run make under alr exec, which sets it from the gnat_llvm toolchain: alr exec -- make $(or $(MAKECMDGOALS),$(.DEFAULT_GOAL)))
endif
#  No default: where the SDL builds live is the builder's choice, and a
#  wrong guess would fail deep in the link
ifndef SDL3_ROOT
$(error SDL3_ROOT is not set. Point it at the directory holding sdl3-prefix, sdl3-ttf-prefix and sdl3-image-prefix (README.md says how to build them))
endif
endif

ADA_RTS ?= $(GNAT_LLVM_PREFIX)/lib/gnat-llvm/wasm32/rts-wasm-emcc-eh
ADA_RUNTIME_LIB = $(ADA_RTS)/adalib/libgnat.a

#  All three built with -fwasm-exceptions (required: freetype inside
#  SDL3_ttf uses setjmp/longjmp, and JS-based SJLJ cannot be mixed with
#  wasm EH in one link).
SDL3_PREFIX ?= $(SDL3_ROOT)/sdl3-prefix
SDL3_TTF_PREFIX ?= $(SDL3_ROOT)/sdl3-ttf-prefix
SDL3_IMAGE_PREFIX ?= $(SDL3_ROOT)/sdl3-image-prefix

#  From emsdk, on PATH
EMCC ?= emcc
EMXX ?= em++
#  Emscripten's cache, if not its own (which must be writable)
EM_CACHE ?=
EM_ENV = $(if $(EM_CACHE),EM_CACHE=$(EM_CACHE))
GPRBUILD ?= gprbuild

#  Runtime files the examples expect, mounted at the same example-relative
#  paths they use natively (Emscripten CWD is "/"): assets/
#  (images, SVG, html; also the "app://" scheme root), css/
#  (runtime-loaded stylesheets), and the Open Sans faces under vendor/,
#  whose Regular pre-js/adi_env.js pins as the fallback face.
EMBED_FLAGS = \
  --embed-file ../examples/assets@/assets \
  --embed-file ../examples/css@/css \
  --embed-file ../vendor/open-sans/static/OpenSans-Regular.ttf@/vendor/open-sans/static/OpenSans-Regular.ttf \
  --embed-file ../vendor/open-sans/static/OpenSans-Bold.ttf@/vendor/open-sans/static/OpenSans-Bold.ttf \
  --embed-file ../vendor/open-sans/static/OpenSans-Italic.ttf@/vendor/open-sans/static/OpenSans-Italic.ttf \
  --embed-file ../vendor/open-sans/static/OpenSans-BoldItalic.ttf@/vendor/open-sans/static/OpenSans-BoldItalic.ttf

#  -fwasm-exceptions is REQUIRED with the -eh runtime (keeps the wasm EH
#  personality / unwind tables).
#
#  blocking (JSPI): emscripten's own run()/callMain must invoke main —
#  it goes through the JSPI promising wrapper so emscripten_sleep can
#  suspend/resume. No pre-js, no INVOKE_RUN=0 (calling the raw _main
#  export would suspend once and never resume). main never resolves;
#  the runtime stays alive naturally.
#
#  callbacks: -sINVOKE_RUN=0 + pre-js defer main until the runtime is
#  up and catch the 'unwind' from emscripten_exit_with_live_runtime.
EMCC_FLAGS ?= -O2 -fwasm-exceptions \
  -sALLOW_MEMORY_GROWTH=1 -sSTACK_SIZE=8388608

ADA_JS_LIBRARY = pre-js/ada_runtime_support.js

#  Wanted in both loop modes: it only sets an environment variable in
#  preRun, so it does not disturb blocking mode's run()/main contract.
ENV_PRE_JS = pre-js/adi_env.js

ifeq ($(LOOP),blocking)
EMCC_FLAGS += -sJSPI -sJSPI_EXPORTS=main
PRE_JS_FLAGS = --pre-js $(ENV_PRE_JS)
else
EMCC_FLAGS += -sINVOKE_RUN=0
PRE_JS_FLAGS = --pre-js $(ENV_PRE_JS) --pre-js pre-js/sdl3_ada_pre.js
endif

#  ---- plutosvg / plutovg (plain C, compiled once for all examples) ----
PLUTO_DIR = ../vendor/plutosvg
PLUTO_SRCS = $(PLUTO_DIR)/source/plutosvg.c $(wildcard $(PLUTO_DIR)/plutovg/source/*.c)
PLUTO_OBJS = $(patsubst %.c,obj/plutosvg/%.o,$(notdir $(PLUTO_SRCS)))
#  -fwasm-exceptions: plutovg's ft-raster uses setjmp/longjmp, which must
#  use wasm-SJLJ to coexist with the EH runtime's wasm exceptions.
PLUTO_CFLAGS = -O2 -std=c99 -fwasm-exceptions \
  -DPLUTOVG_BUILD -DPLUTOVG_BUILD_STATIC \
  -DPLUTOSVG_BUILD -DPLUTOSVG_BUILD_STATIC \
  -I$(PLUTO_DIR)/source -I$(PLUTO_DIR)/plutovg/source -I$(PLUTO_DIR)/plutovg/include

#  ---- rlottie (C++, compiled once for all examples) ----
#  LOTTIE_NO_THREADS keeps config.h from defining LOTTIE_THREAD_SUPPORT,
#  and LOTTIE_LOGGING_SUPPORT is never defined; those two guard every
#  std::thread use in the library. The Ada side has no tasking of its
#  own, so the result has no thread or pthread imports at all.
RL_DIR = ../vendor/rlottie
RL_SRCS = $(filter-out %vdrawhelper_neon.cpp,$(wildcard $(RL_DIR)/src/lottie/*.cpp) \
  $(wildcard $(RL_DIR)/src/lottie/zip/*.cpp) \
  $(wildcard $(RL_DIR)/src/vector/*.cpp) $(wildcard $(RL_DIR)/src/vector/freetype/*.cpp) \
  $(wildcard $(RL_DIR)/src/vector/stb/*.cpp) $(wildcard $(RL_DIR)/src/binding/c/*.cpp))
RL_OBJS = $(patsubst %.cpp,obj/rlottie/%.o,$(notdir $(RL_SRCS)))

RL_CXXFLAGS = -O2 -std=c++14 -fwasm-exceptions -fno-rtti \
  -fvisibility=hidden -Wno-unused-parameter \
  -DRLOTTIE_BUILD -DLOTTIE_NO_THREADS \
  -I$(RL_DIR)/inc -I$(RL_DIR)/src -I$(RL_DIR)/src/lottie \
  -I$(RL_DIR)/src/lottie/zip -I$(RL_DIR)/src/vector \
  -I$(RL_DIR)/src/vector/freetype -I$(RL_DIR)/src/vector/stb \
  -I$(RL_DIR)/src/binding/c

VPATH = $(PLUTO_DIR)/source:$(PLUTO_DIR)/plutovg/source:\
$(RL_DIR)/src/lottie:$(RL_DIR)/src/lottie/zip:$(RL_DIR)/src/vector:\
$(RL_DIR)/src/vector/freetype:$(RL_DIR)/src/vector/stb:$(RL_DIR)/src/binding/c

obj/plutosvg/%.o: %.c
	@mkdir -p obj/plutosvg
	$(EM_ENV) $(EMCC) $(PLUTO_CFLAGS) -c $< -o $@

obj/rlottie/%.o: %.cpp
	@mkdir -p obj/rlottie
	$(EM_ENV) $(EMXX) $(RL_CXXFLAGS) -c $< -o $@

#  ---- Runtime units the wasm runtimes leave out ----
#  Plain Ada, copied from the native runtime of the same toolchain under
#  the names gprbuild expects: GNAT.SHA256, and the image of a
#  Wide_Wide_Character, which a tagged type holding one needs.
RTS_UNITS = gnat-sha256=g-sha256 gnat-secure_hashes=g-sechas \
  gnat-secure_hashes-sha2_common=g-shshco gnat-secure_hashes-sha2_32=g-shsh32 \
  gnat-byte_swapping=g-bytswa system-img_wchar=s-imgwch
NATIVE_RTS = $(wildcard $(GNAT_LLVM_PREFIX)/lib/gnat-llvm/*/rts-native/adainclude)

#  GNAT.SHA256 has no body.
obj/rts/copied:
	@mkdir -p obj/rts
	@set -e; for u in $(RTS_UNITS); do for x in ads adb; do \
	  f="$(NATIVE_RTS)/$${u#*=}.$$x"; \
	  if [ $$x = ads ] || [ -f "$$f" ]; then cp "$$f" "obj/rts/$${u%=*}.$$x"; fi; \
	done; done
	@touch $@

#  ---- Ada compile + bind ----
#  .PHONY so gprbuild's own dependency tracking decides what to rebuild.
#  -j0 is one gprbuild spreading independent units over every core, which
#  is not the same thing as the concurrent gprbuild processes the
#  showcase loop is careful to avoid.
.PHONY: ada-objs
ada-objs: obj/rts/copied
	$(GPRBUILD) --target=llvm --RTS=$(ADA_RTS) -c -b -p -j0 \
	  -P adi_wasm.gpr -XWASM_EXAMPLE=$(EXAMPLE) -XWASM_MAIN_LOOP=$(LOOP)

#  ---- Link ----
#  The shared obj dir holds every built example's main + binder objects;
#  link exactly this example's closure: all library objects (other
#  examples' generated style/UI packages are gc'd by wasm-ld) minus all
#  mains and binders, plus this example's own two.
EXAMPLE_MAINS := $(shell sed -n 's/^[[:space:]]*"\([a-z0-9_]*\)\.adb".*/\1/p' ../examples/examples.gpr)
MAINS_RE := b__.*|$(shell echo $(EXAMPLE_MAINS) | tr ' ' '|')

#  Custom shell: Bulma top bar with example switcher instead of the
#  default emscripten developer shell.
SHELL_FILE = site/shell.html

build/$(EXAMPLE).html: ada-objs $(PLUTO_OBJS) $(RL_OBJS) $(ADA_JS_LIBRARY) $(ENV_PRE_JS) $(SHELL_FILE)
	@mkdir -p build
	objs="$$(ls obj/$(LOOP)/*.o | grep -v -E '/($(MAINS_RE))\.o$$')"; \
	$(EM_ENV) $(EMCC) $(EMCC_FLAGS) \
	  --shell-file $(SHELL_FILE) \
	  $(PRE_JS_FLAGS) --js-library $(ADA_JS_LIBRARY) \
	  $$objs \
	  obj/$(LOOP)/$(EXAMPLE).o obj/$(LOOP)/b__$(EXAMPLE).o \
	  $(PLUTO_OBJS) \
	  $(RL_OBJS) \
	  $(ADA_RUNTIME_LIB) \
	  $(SDL3_TTF_PREFIX)/lib/libSDL3_ttf.a \
	  $(SDL3_IMAGE_PREFIX)/lib/libSDL3_image.a \
	  $(SDL3_PREFIX)/lib/libSDL3.a \
	  $(EMBED_FLAGS) \
	  -o $@

all: build/$(EXAMPLE).html

#  ---- Showcase: every example expected to work in the browser ----
#  Excluded: runtime_css_example (its whole point is filesystem
#  live-reload), text_editor_example (native file dialogs),
#  hello_raw_example (renders identically to hello_example).
#  Sequential builds — NEVER run gprbuild concurrently.
SHOWCASE_EXAMPLES = \
  hello_example label_example button_example \
  slider_example value_input_example text_input_example combo_box_example \
  list_box_example stack_example grid_example \
  gradient_example image_example animated_image_example assets_example \
  rlottie_example \
  font_example transition_example material_demo \
  dialog_example html_view_example overflow_example demo_flex demo_block demo_box \
  svg_example

showcase: $(PLUTO_OBJS) $(RL_OBJS)
	@fail=""; \
	for e in $(SHOWCASE_EXAMPLES); do \
	  echo "=== $$e"; \
	  $(MAKE) --no-print-directory EXAMPLE=$$e LOOP=$(LOOP) || fail="$$fail $$e"; \
	done; \
	cp site/index.html build/index.html; \
	if [ -n "$$fail" ]; then echo "FAILED:$$fail"; exit 1; \
	else echo "Showcase complete: build/index.html"; fi

serve:
	cd build && python3 -m http.server 8000

#  ---- dist: content-hashed names (cache busting), hac_web pattern ----
#  Inner example pages keep plain names so bookmarks and deep links stay
#  stable. Their .js/.wasm are copied as name-<hash12>.ext with references
#  rewritten inside-out: the wasm name inside the js first, then the js
#  itself is hashed. Each page's js hash also goes into index.html's BUILD
#  map, which the navigator appends to the iframe URL — otherwise a
#  plain-named page could be served from cache against a fresh build.
DIST ?= dist
dist: showcase
	rm -rf $(DIST)
	mkdir -p $(DIST)
	@set -e; \
	map=""; \
	for e in $(SHOWCASE_EXAMPLES); do \
	  wh=$$(sha256sum build/$$e.wasm | cut -c1-12); \
	  cp build/$$e.wasm $(DIST)/$$e-$$wh.wasm; \
	  sed "s/$$e\.wasm/$$e-$$wh.wasm/g" build/$$e.js > $(DIST)/.js.tmp; \
	  jh=$$(sha256sum $(DIST)/.js.tmp | cut -c1-12); \
	  mv $(DIST)/.js.tmp $(DIST)/$$e-$$jh.js; \
	  sed "s/$$e\.js/$$e-$$jh.js/g" build/$$e.html > $(DIST)/$$e.html; \
	  map="$$map\"$$e\":\"$$jh\","; \
	done; \
	sed "s|var BUILD = {};|var BUILD = {$${map%,}};|" site/index.html > $(DIST)/index.html; \
	grep -q '"material_demo":' $(DIST)/index.html; \
	cp site/og.png $(DIST)/og.png; \
	echo "Packaged into $(DIST)/ with hashed js/wasm names"

serve-dist:
	cd $(DIST) && python3 -m http.server 8000

clean:
	rm -rf obj build $(DIST)

.PHONY: all serve serve-dist dist clean showcase
