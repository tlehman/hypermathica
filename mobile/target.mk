# Compiles Lean for one target; invoked by build-common.sh, which sets W B OUT CC CXX AR TFLAGS DEFS ...
S := $(W)/lean4/src
OPT := -O3 -DNDEBUG
VIS := -fvisibility=hidden -ffunction-sections -fdata-sections -fPIC -ffp-contract=off

# What leanc passes for Lean-generated C. LEAN_EXPORTING keeps every definition in the dynamic
# symbol table, which is where the interpreter looks compiled code up (dlsym).
LEANC_FLAGS := $(TFLAGS) $(OPT) $(VIS) -fstack-clash-protection -DLEAN_EXPORTING -I$(B)/inc -w
CXXFLAGS := $(TFLAGS) $(OPT) $(VIS) -fvisibility-inlines-hidden -std=c++20 $(DEFS) \
  -DLEAN_EXPORTING -DLEAN_MULTI_THREAD -DLEAN_USE_GMP -DLEAN_MMAP -D__CLANG__ '-DLEAN_BUILD_TYPE="Release"' \
  -I$(S) -I$(B) -I$(B)/inc -I$(OUT)/include -w
MI_FLAGS := -DMI_SHARED_LIB -DMI_SHARED_LIB_EXPORT -DMI_MAX_ALIGN_SIZE=8 -DMI_SECURE=0 \
  -I$(W)/mimalloc/include -I$(W)/mimalloc/src

CPP := $(patsubst $(S)/%.cpp,%,$(filter-out %/ffi.cpp,$(wildcard \
    $(S)/runtime/*.cpp $(S)/runtime/uv/*.cpp $(S)/util/*.cpp $(S)/kernel/*.cpp \
    $(S)/library/*.cpp $(S)/library/constructions/*.cpp $(S)/initialize/*.cpp))) util/ffi
CPP_O := $(CPP:%=$(B)/cpp/%.o)
CAD_O := $(patsubst $(W)/cadical/src/%.cpp,$(B)/cadical/%.o,$(filter-out %/cadical.cpp %/mobical.cpp,$(wildcard $(W)/cadical/src/*.cpp))) \
  $(patsubst $(W)/cadical/src/%.c,$(B)/cadical/%.o,$(wildcard $(W)/cadical/src/*.c))
C_SRC := $(shell cd $(W)/c && find Init Std Lean Init.c Std.c Lean.c -name '*.c' | grep -v '[.]tmp[.]c' | sort)
obj = $(patsubst %.c,$(B)/c/%.o,$(filter $(1).c $(1)/%,$(C_SRC)))

LIBNAMES := leancpp cadical Init Std Lean
cpp: $(OUT)/lib/libleancpp.a $(OUT)/lib/libcadical.a
all: $(LIBNAMES:%=$(OUT)/lib/lib%.a) $(OUT)/lib/$(SHARED)
.PHONY: all cpp

# compile to a temporary name first, so that an interrupted run never leaves half an object behind
cc = @mkdir -p $(@D); echo "CC $(<F)"; $(1) -c $< -o $@.tmp && mv $@.tmp $@

$(B)/c/%.o: $(W)/c/%.c $(B)/inc/lean/lean.h
	$(call cc,$(CC) $(LEANC_FLAGS))
$(B)/cpp/runtime/mimalloc.o: CXXFLAGS := $(MI_FLAGS) $(CXXFLAGS)
$(B)/cpp/runtime/cadical.o: CXXFLAGS += -DLEAN_CADICAL -I$(W)/cadical/src
$(B)/cpp/util/ffi.o: $(B)/util/ffi.cpp
	$(call cc,$(CXX) $(CXXFLAGS))
$(B)/cpp/%.o: $(S)/%.cpp $(B)/githash.h
	$(call cc,$(CXX) $(CXXFLAGS))
$(B)/cadical/%.o: $(W)/cadical/src/%.cpp
	$(call cc,$(CXX) $(TFLAGS) -std=c++11 $(OPT) $(VIS) -DNBUILD -DNCLOSEFROM -w)
$(B)/cadical/%.o: $(W)/cadical/src/%.c
	$(call cc,$(CC) $(TFLAGS) $(OPT) $(VIS) -DNBUILD -DNCLOSEFROM -w)

define lib
$(OUT)/lib/lib$(1).a: $(2)
	@echo "AR $$@"; $(AR) rcs $$@.tmp $$^ && mv $$@.tmp $$@
endef
$(eval $(call lib,leancpp,$(CPP_O)))
$(eval $(call lib,cadical,$(CAD_O)))
$(eval $(call lib,Init,$(call obj,Init)))
$(eval $(call lib,Std,$(call obj,Std)))
$(eval $(call lib,Lean,$(call obj,Lean)))

# one self-contained library: Init + Std + Lean + C++ + gmp + libuv + cadical
$(OUT)/lib/$(SHARED): $(LIBNAMES:%=$(OUT)/lib/lib%.a)
	@echo "LINK $@"; $(CXX) $(TFLAGS) -shared -o $@.tmp $(SHARED_LDFLAGS) $(LIBS) && mv $@.tmp $@
