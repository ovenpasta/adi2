#  Android build of adi2 examples.
#
#  Pipeline: rlottie's C++ is compiled once with the NDK; gprbuild
#  (GNAT-LLVM) compiles Adi into a static library, and the examples with it,
#  rlottie and the Ada runtime into libmain.so; javac and d8 compile SDL's
#  Java part and java/; aapt2, zipalign and apksigner make the APK. No Gradle.
#
#    alr exec -- make EXAMPLE=label_example SDL3_ROOT=...
#    alr exec -- make showcase SDL3_ROOT=...    # all, with a list to choose from
#    alr exec -- make check SDL3_ROOT=...       # Adi's headless tests
#
#  Prerequisites and variables: README.md. The desktop build (../adi.gpr,
#  alr) is completely independent of this.

.DEFAULT_GOAL := all
SHELL := /bin/bash -o pipefail

EXAMPLE ?= label_example
ANDROID_ABIS ?= arm64-v8a
#  development: assertions, Adi.Log in logcat, live CSS. Or release.
PROFILE ?= development
OUT ?= build
JOBS ?= 0

#  ---- The app ----
APP_ID ?= org.example.adi
APP_LABEL ?= Adi
APP_VERSION ?= 0.9.0
APP_VERSION_CODE ?= 1
MIN_API ?= 29
#  This one is made on first use, for tests only: never for an app that is
#  published. One of your own must exist.
TEST_KEYSTORE = $(HOME)/.android/adi2-test.keystore
KEYSTORE ?= $(TEST_KEYSTORE)
KEYSTORE_PASS ?= android
export KEYSTORE_PASS

#  As in ../wasm, whose showcase leaves out the same: text_editor_example
#  (Android's file dialogs give no paths) and hello_raw_example (the same
#  as hello_example). runtime_css_example has a file system here.
SHOWCASE_EXAMPLES = \
  hello_example label_example button_example \
  slider_example value_input_example text_input_example combo_box_example \
  list_box_example stack_example grid_example \
  gradient_example image_example animated_image_example assets_example \
  rlottie_example \
  font_example transition_example material_demo \
  dialog_example html_view_example overflow_example demo_flex demo_block demo_box \
  svg_example runtime_css_example

#  Name of the APK, and what is in it
APP ?= $(EXAMPLE)
PROGRAMS ?= $(EXAMPLE)

ifneq ($(filter-out clean,$(or $(MAKECMDGOALS),$(.DEFAULT_GOAL))),)
ifndef GNAT_LLVM_PREFIX
$(error GNAT_LLVM_PREFIX is not set. Run make under alr exec, which sets it from the gnat_llvm toolchain: alr exec -- make $(MAKECMDGOALS))
endif
ifndef ANDROID_NDK
$(error ANDROID_NDK is not set. Point it at the Android NDK, r28 or later)
endif
ifndef SDL3_ROOT
$(error SDL3_ROOT is not set. Point it at the output of build_sdl3.sh (README.md))
endif
endif
export ANDROID_NDK

override OUT := $(abspath $(OUT))
ifeq ($(strip $(OUT)),)
$(error OUT is empty)
endif
GPRBUILD ?= gprbuild
#  d8 and apksigner look for java on the PATH as well
ifdef JAVA_HOME
export PATH := $(JAVA_HOME)/bin:$(PATH)
endif
SDK_TOOLS = $(lastword $(sort $(wildcard $(ANDROID_SDK)/build-tools/*)))
SDK_PLATFORM = $(lastword $(sort $(wildcard $(ANDROID_SDK)/platforms/android-*)))
NDK_BIN = $(wildcard $(ANDROID_NDK)/toolchains/llvm/prebuilt/*/bin)

#  Android_App and Android_Log: in a release, or in GNAT-LLVM's sources
GNAT_ANDROID = $(firstword $(wildcard \
  $(GNAT_LLVM_PREFIX)/share/gnat-llvm/android/app/lib \
  $(GNAT_LLVM_PREFIX)/android/app/lib))

triple = $(patsubst arm64-v8a,aarch64-linux-android,$(patsubst \
  armeabi-v7a,armv7a-linux-androideabi,$(patsubst x86_64,x86_64-linux-android,$1)))
export GPR_PROJECT_PATH := $(GNAT_ANDROID)
#  gprbuild for ABI $1: one at a time in this tree
gpr = $(GPRBUILD) -q -p -j$(JOBS) \
  --config=$(GNAT_LLVM_PREFIX)/lib/gnat-llvm/$(call triple,$1)/rts-android/android.cgpr \
  -XANDROID_ABI=$1 -XADI_BUILD_PROFILE=$(PROFILE) -XBUILD_DIR=$(OUT)/obj

#  ---- rlottie (C++, compiled once for each ABI) ----
#  -U__ARM_NEON__: its NEON code needs 32-bit ARM assembler that Clang does
#  not take. Clang's C++ runtime goes in statically: nothing else in
#  libmain.so is C++, and no C++ object leaves it.
RL_DIR = ../vendor/rlottie
RL_SRCS = $(wildcard $(RL_DIR)/src/lottie/*.cpp $(RL_DIR)/src/lottie/zip/*.cpp \
  $(RL_DIR)/src/vector/*.cpp $(RL_DIR)/src/vector/freetype/*.cpp \
  $(RL_DIR)/src/vector/stb/*.cpp $(RL_DIR)/src/binding/c/*.cpp)
RL_CXXFLAGS = -O2 -fPIC -std=c++14 -fno-exceptions -fno-rtti \
  -fvisibility=hidden -Wno-unused-parameter -DRLOTTIE_BUILD -U__ARM_NEON__ \
  $(addprefix -I$(RL_DIR)/,inc src src/lottie src/lottie/zip src/vector \
    src/vector/freetype src/vector/stb src/binding/c)
VPATH = $(sort $(dir $(RL_SRCS)))

define rlottie_rules
$(OUT)/obj/$1/rlottie/%.o: %.cpp
	@mkdir -p $$(@D)
	@echo "clang++ $1 $$(<F)"
	@$$(NDK_BIN)/clang++ --target=$$(call triple,$1)$(MIN_API) $$(RL_CXXFLAGS) -c $$< -o $$@
$(OUT)/obj/$1/librlottie.a: $(patsubst %.cpp,$(OUT)/obj/$1/rlottie/%.o,$(notdir $(RL_SRCS)))
	@$$(NDK_BIN)/llvm-ar rcs $$@ $$^
endef
$(foreach abi,arm64-v8a armeabi-v7a x86_64,$(eval $(call rlottie_rules,$(abi))))

RL_LIBS = $(patsubst %,$(OUT)/obj/%/librlottie.a,$(ANDROID_ABIS))

#  ---- libmain.so ----
ADA_DIRS = $(abspath ../examples ../examples/generated) $(EXTRA_DIRS)
APP_DIR = $(OUT)/apk/$(APP)

.PHONY: native
native: $(RL_LIBS)
	@set -e; for abi in $(ANDROID_ABIS); do \
	  $(MAKE) --no-print-directory native-abi ABI=$$abi; done

ABI ?= $(firstword $(ANDROID_ABIS))
GEN = $(OUT)/obj/$(ABI)/$(PROFILE)/$(APP)/gen

.PHONY: native-abi
native-abi:
	@mkdir -p $(GEN) $(APP_DIR)/lib/$(ABI)
	@./programs.sh $(PROGRAMS) > $(GEN)/new && ./if_changed.sh $(GEN)/new $(GEN)/adi_android_programs.ads
	@./programs.sh --body $(PROGRAMS) > $(GEN)/new && ./if_changed.sh $(GEN)/new $(GEN)/adi_android_programs.adb
	@{ echo adi_android_programs.ads; ./sources.sh "src/app $(ADA_DIRS)" \
	    adi_android_main $(PROGRAMS); echo adi_android_programs.adb; } \
	  > $(GEN)/sources.txt
	$(call gpr,$(ABI)) -P adi_app.gpr -XADI_APP_NAME=$(APP) \
	  -XADI_APP_DIRS="$(ADA_DIRS)" \
	  -XADI_APP_LIBS="$(OUT)/obj/$(ABI)/librlottie.a $(SDL3_ROOT)/$(ABI)/lib/libSDL3_ttf.so $(SDL3_ROOT)/$(ABI)/lib/libSDL3.so -nostdlib++ -lc++_static -lc++abi -llog"
	@for so in $(OUT)/obj/$(ABI)/$(PROFILE)/$(APP)/lib/libmain.so \
	    $(SDL3_ROOT)/$(ABI)/lib/libSDL3.so $(SDL3_ROOT)/$(ABI)/lib/libSDL3_ttf.so; do \
	  $(NDK_BIN)/llvm-strip -o $(APP_DIR)/lib/$(ABI)/$${so##*/} $$so || exit 1; done

#  ---- Assets ----
#  The files that the examples expect, at the example-relative paths they
#  use. AdiActivity copies them to the app's files directory, where the
#  programs run. One that is gone from the sources stays until make clean.
#  With the licences of what is linked in or unpacked, only for reading. The
#  GNAT runtime is under the GPL with the GCC Runtime Library Exception.
LICENSES = ../LICENSE=Adi.txt \
  $(SDL3_ROOT)/LICENSE-SDL3.txt=SDL3.txt \
  $(SDL3_ROOT)/LICENSE-SDL3_ttf.txt=SDL3_ttf.txt \
  $(SDL3_ROOT)/LICENSE-FreeType.txt=FreeType.txt \
  $(SDL3_ROOT)/LICENSE-HarfBuzz.txt=HarfBuzz.txt \
  $(ANDROID_NDK)/NOTICE.toolchain=NDK-toolchain.txt \
  $(GNAT_LLVM_PREFIX)/COPYING3=GNAT-GPL-3.0.txt \
  ../vendor/json-ada/LICENSE.txt=json-ada.txt \
  ../vendor/open-sans/OFL.txt=OpenSans.txt \
  ../examples/assets/NOTICE.md=example-assets.md \
  ../vendor/rlottie/COPYING=rlottie.txt \
  $(foreach f,$(wildcard ../vendor/rlottie/licenses/*),$(f)=rlottie-$(notdir $(f))) \
  $(foreach f,$(wildcard ../vendor/wuffada/LICENSES/*),$(f)=wuffada-$(notdir $(f)))
.PHONY: assets
assets:
	@mkdir -p $(APP_DIR)/assets/vendor/open-sans/static
	@cp -r ../examples/assets ../examples/css $(APP_DIR)/assets/
	@cp $(patsubst %,../vendor/open-sans/static/OpenSans-%.ttf,Regular Bold Italic BoldItalic) \
	  $(APP_DIR)/assets/vendor/open-sans/static/
	@cd $(APP_DIR)/assets && find assets css vendor -type f | sort > files.txt
	@printf '%s\n' $(PROGRAMS) > $(APP_DIR)/assets/programs.txt
	@mkdir -p $(APP_DIR)/assets/licenses
	@set -e; for pair in $(LICENSES); do \
	  cp "$${pair%%=*}" "$(APP_DIR)/assets/licenses/$${pair##*=}"; done

#  ---- APK ----
#  Libraries stay uncompressed (jar -0) and aligned, to be mapped from it.
.PHONY: all
all: native assets
	@test -x "$(SDK_TOOLS)/aapt2" -a -f "$(SDK_PLATFORM)/android.jar" || \
	  { echo "ANDROID_SDK has no build-tools or platform: \"$(ANDROID_SDK)\""; exit 1; }
	@test -f "$(KEYSTORE)" -o "$(KEYSTORE)" = "$(TEST_KEYSTORE)" || \
	  { echo "no KEYSTORE $(KEYSTORE)"; exit 1; }
	@mkdir -p $(APP_DIR)/classes
	javac -nowarn -Xlint:-options -Xlint:-deprecation -encoding UTF-8 \
	  -source 11 -target 11 -classpath $(SDK_PLATFORM)/android.jar \
	  -d $(APP_DIR)/classes $$(find java $(SDL3_ROOT)/java -name '*.java')
	find $(APP_DIR)/classes -name '*.class' -print0 | xargs -0 \
	  $(SDK_TOOLS)/d8 --min-api $(MIN_API) \
	  --lib $(SDK_PLATFORM)/android.jar --output $(APP_DIR)
	@sed -e 's/@APP_ID@/$(APP_ID)/; s/@APP_LABEL@/$(APP_LABEL)/; s/@MIN_API@/$(MIN_API)/' \
	  -e 's/@APP_VERSION@/$(APP_VERSION)/; s/@APP_VERSION_CODE@/$(APP_VERSION_CODE)/' \
	  $(if $(word 2,$(PROGRAMS)),\
	    -e 's/@SINGLE@/false/; /<!-- SINGLE/$(comma)/<!-- END SINGLE/d',\
	    -e 's/@SINGLE@/true/; /<!-- LIST/$(comma)/<!-- END LIST/d') \
	  AndroidManifest.xml.in > $(APP_DIR)/AndroidManifest.xml
	$(SDK_TOOLS)/aapt2 compile --dir res -o $(APP_DIR)/res.zip
	$(SDK_TOOLS)/aapt2 link -o $(APP_DIR)/base.zip --manifest $(APP_DIR)/AndroidManifest.xml \
	  -I $(SDK_PLATFORM)/android.jar -A $(APP_DIR)/assets \
	  $(if $(filter development,$(PROFILE)),--debug-mode) $(APP_DIR)/res.zip
	cd $(APP_DIR) && jar -u -M -0 -f base.zip classes.dex \
	  $(addprefix lib/,$(ANDROID_ABIS))
	$(SDK_TOOLS)/zipalign -f -P 16 4 $(APP_DIR)/base.zip $(OUT)/$(APP).apk
	@test -f "$(KEYSTORE)" || { mkdir -p "$(dir $(KEYSTORE))" && \
	  keytool -genkeypair -keystore "$(KEYSTORE)" -storepass:env KEYSTORE_PASS -dname "CN=Adi test" -alias test -keyalg RSA \
	  -keysize 2048 -validity 10000 2> /dev/null; }
	$(SDK_TOOLS)/apksigner sign --v4-signing-enabled false --ks "$(KEYSTORE)" \
	  --ks-pass env:KEYSTORE_PASS $(OUT)/$(APP).apk
	@ls -l $(OUT)/$(APP).apk

comma := ,

.PHONY: showcase
showcase:
	@$(MAKE) --no-print-directory all APP=showcase \
	  PROGRAMS="$(SHOWCASE_EXAMPLES) self_check"

#  ---- Headless tests ----
#  SDL3_ROOT needs the static libraries: build_sdl3.sh with SDL_STATIC=ON
TESTS ?= styles layout_test css_parser_test text_buffer_test \
  text_layout_test html_view_test svg_test image_decoder_test \
  rlottie_prepare_test dispatch_test settings_test touch_test font_test \
  window_handle_test set_focus_test app_loop_test
TEST_ABI ?= x86_64
.PHONY: check check-examples
#  The examples too, as on a phone (src/tests/android_driver.c): each must keep
#  running for a few seconds, and self_check must pass.
check-examples:
	@$(MAKE) --no-print-directory check \
	  TESTS="--examples self_check $(SHOWCASE_EXAMPLES)"
check: $(OUT)/obj/$(TEST_ABI)/librlottie.a
	@mkdir -p $(OUT)/obj/$(TEST_ABI)/$(PROFILE)/tests/bin
	@./check.sh '$(call gpr,$(TEST_ABI))' \
	  $(OUT)/obj/$(TEST_ABI)/$(PROFILE)/tests/bin \
	  "$(OUT)/obj/$(TEST_ABI)/librlottie.a $(SDL3_ROOT)/$(TEST_ABI)/lib/libSDL3_ttf.a $(SDL3_ROOT)/$(TEST_ABI)/lib/libSDL3.a -nostdlib++ -lc++_static -lc++abi" \
	  $(TEST_ABI) $(TESTS)

#  Only what this Makefile makes: OUT may be a directory with other things
clean:
	rm -rf "$(OUT)/obj" "$(OUT)/apk"
.PHONY: clean
