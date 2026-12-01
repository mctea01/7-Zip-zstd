LIBS = $(LIBS) oleaut32.lib ole32.lib

# CFLAGS = $(CFLAGS) -DZ7_NO_UNICODE
!IFNDEF MY_NO_UNICODE
# CFLAGS = $(CFLAGS) -DUNICODE -D_UNICODE
!ENDIF

CC = clang-cl
LD = lld-link
AR = llvm-lib
RC = llvm-rc

!IFNDEF O
!IFDEF PLATFORM
O=$(PLATFORM)
!ELSE
O=o
!ENDIF
!ENDIF

# LFLAGS = $(LFLAGS) /guard:cf


!IF "$(PLATFORM)" == "x64"
# The LZMA MASM sources require directives that llvm-ml does not support.
MY_ML = ml64 -WX
!ELSEIF "$(PLATFORM)" == "arm64"
MY_ML = armasm64
!ELSEIF "$(PLATFORM)" == "arm"
MY_ML = armasm -WX
!ELSEIF "$(PLATFORM)" == "arm64"
MY_ML = armasm
!ELSE
MY_ML = ml -WX /safeseh
# -DABI_CDECL
!ENDIF

# MY_ML = "$(MY_ML) -Fl$O\asm\


!IFDEF UNDER_CE
RFLAGS = $(RFLAGS) -dUNDER_CE
!IFDEF MY_CONSOLE
LFLAGS = $(LFLAGS) /ENTRY:mainACRTStartup
!ENDIF
!ELSE
!IFDEF OLD_COMPILER
LFLAGS = $(LFLAGS) -OPT:NOWIN98
!ENDIF
!IF "$(PLATFORM)" != "arm" && "$(PLATFORM)" != "arm64"
CFLAGS = $(CFLAGS) -Gr
!ENDIF
LIBS = $(LIBS) user32.lib advapi32.lib shell32.lib
!ENDIF

!IF "$(PLATFORM)" == "arm"
COMPL_ASM = $(MY_ML) $** $O/$(*B).obj
!ELSEIF "$(PLATFORM)" == "arm64"
COMPL_ASM = $(MY_ML) $** $O/$(*B).obj
!ELSE
COMPL_ASM = $(MY_ML) -c -Fo$O/ $**
!ENDIF

CFLAGS_c_switch = -c -Fo$O/

CFLAGS = $(CFLAGS) -nologo -c -Fo$O/ -W4 -EHsc -Gy -GR- -Gw -flto=full

!IF "$(ZIP7_DARKMODE)" == "1"
CFLAGS = $(CFLAGS) -DZIP7_DARKMODE=1
CFLAGS_CPP = /std:c++20
RFLAGS = $(RFLAGS) -dZIP7_DARKMODE=1
!ENDIF

# !IFDEF MY_DYNAMIC_LINK
!IF "$(MY_DYNAMIC_LINK)" != ""
CFLAGS = $(CFLAGS) -MD
!ELSE
!IFNDEF MY_SINGLE_THREAD
CFLAGS = $(CFLAGS) -MT
!ENDIF
!ENDIF


CFLAGS = $(CFLAGS_COMMON) $(CFLAGS)


CFLAGS = $(CFLAGS) -GS- -Zc:wchar_t

!IFDEF MY_CONSOLE
CFLAGS = $(CFLAGS) -D_CONSOLE
!ENDIF

!IFNDEF UNDER_CE
!IF "$(PLATFORM)" == "arm"
CFLAGS = $(CFLAGS) -D_ARM_WINAPI_PARTITION_DESKTOP_SDK_AVAILABLE
!ENDIF
!ENDIF

CFLAGS_O1 = $(CFLAGS) -O1
CFLAGS_O2 = $(CFLAGS) -O2 /Ob3

LFLAGS = $(LFLAGS) -nologo -OPT:REF -OPT:ICF -INCREMENTAL:NO

!IFNDEF UNDER_CE
LFLAGS = $(LFLAGS) /LARGEADDRESSAWARE
!IF "$(ZIP7_DARKMODE)" == "1"
LFLAGS = $(LFLAGS) /DEPENDENTLOADFLAG:0x800
!ENDIF
!ENDIF

!IFDEF DEF_FILE
LFLAGS = $(LFLAGS) -DLL -DEF:$(DEF_FILE)
!ENDIF

!IF "$(PLATFORM)" == "arm64"
# we can get better compression ratio with ARM64 filter if we change alignment to 4096
# LFLAGS = $(LFLAGS) /FILEALIGN:4096
!ENDIF

!IFNDEF DEF_FILE
!IF "$(PLATFORM)" == "x86" || "$(PLATFORM)" == "arm"
LFLAGS = $(LFLAGS) /STACK:2097152
!ELSE IF "$(PLATFORM)" == "x64" || "$(PLATFORM)" == "arm64" || "$(PLATFORM)" == "ia64"
LFLAGS = $(LFLAGS) /STACK:8388608
!ENDIF
!ENDIF

!IFDEF SUB_SYS_VER

!IF "$(ZIP7_DARKMODE)" == "1"
MY_SUB_SYS_VER=6.00
!ELSE
MY_SUB_SYS_VER=5.02
!ENDIF

!IFDEF MY_CONSOLE
LFLAGS = $(LFLAGS) /SUBSYSTEM:console,$(MY_SUB_SYS_VER)
!ELSE
LFLAGS = $(LFLAGS) /SUBSYSTEM:windows,$(MY_SUB_SYS_VER)
!ENDIF

!ENDIF


!IF "$(PLATFORM)" == "x86"
CLANG_FLAGS_TARGET = --target=i686-pc-windows-msvc
!ELSEIF "$(PLATFORM)" == "x64"
CLANG_FLAGS_TARGET = --target=x86_64-pc-windows-msvc
!ELSEIF "$(PLATFORM)" == "arm64"
CLANG_FLAGS_TARGET = --target=aarch64-pc-windows-msvc
!ELSEIF "$(PLATFORM)" == "arm"
CLANG_FLAGS_TARGET = --target=armv7-pc-windows-msvc
!ENDIF

CLANG_CL = $(CC) $(CLANG_FLAGS_TARGET)
COMPL_ASM_CLANG = $(CLANG_CL) -nologo -c -Fo$O/ -W4 -WX $**

PROGPATH = $O\$(PROG)

COMPL_O1   = $(CLANG_CL) $(CFLAGS_O1) $(CFLAGS_CPP) $**
COMPL_O2   = $(CLANG_CL) $(CFLAGS_O2) $**
COMPL_PCH  = $(CLANG_CL) $(CFLAGS_O1) $(CFLAGS_CPP) -Yc"StdAfx.h" -Fp$O/a.pch $**
COMPL      = $(CLANG_CL) $(CFLAGS_O1) $(CFLAGS_CPP) -Yu"StdAfx.h" -Fp$O/a.pch $**
COMPLB    = $(CLANG_CL) $(CFLAGS_O1) $(CFLAGS_CPP) -Yu"StdAfx.h" -Fp$O/a.pch $<
COMPLB_O2  = $(CLANG_CL) $(CFLAGS_O2) $(CFLAGS_CPP) $<
# COMPLB_O2  = $(CLANG_CL) $(CFLAGS_O2) -Yu"StdAfx.h" -Fp$O/a.pch $<

CFLAGS_C_ALL = $(CFLAGS_O2) $(CFLAGS_C_SPEC)

CCOMPL_PCH  = $(CLANG_CL) $(CFLAGS_C_ALL) -Yc"Precomp.h" -Fp$O/a.pch $**
CCOMPL_USE  = $(CLANG_CL) $(CFLAGS_C_ALL) -Yu"Precomp.h" -Fp$O/a.pch $**
CCOMPLB_USE = $(CLANG_CL) $(CFLAGS_C_ALL) -Yu"Precomp.h" -Fp$O/a.pch $<
CCOMPL      = $(CLANG_CL) $(CFLAGS_C_ALL) $**
CCOMPLB     = $(CLANG_CL) $(CFLAGS_C_ALL) $<

COMPL  = $(COMPL) -FI StdAfx.h
COMPLB = $(COMPLB) -FI StdAfx.h
CCOMPL_USE = $(CCOMPL_USE) -FI Precomp.h
CCOMPLB_USE = $(CCOMPLB_USE) -FI Precomp.h

all: $(PROGPATH)

clean:
	-del /Q $(PROGPATH) $O\*.exe $O\*.dll $O\*.obj $O\*.lib $O\*.exp $O\*.res $O\*.pch $O\*.asm

$O:
	if not exist "$O" mkdir "$O"
$O/asm:
	if not exist "$O/asm" mkdir "$O/asm"

$(PROGPATH): $O $O/asm $(OBJS) $(DEF_FILE)
	$(LD) $(LFLAGS) -out:$(PROGPATH) @<<
$(OBJS)
$(LIBS)
<<

!IFNDEF NO_DEFAULT_RES
$O\resource.res: $(*B).rc
	$(RC) $(RFLAGS) /fo $@ $**
!ENDIF
$O\StdAfx.obj: $(*B).cpp
	$(COMPL_PCH)

predef: empty.c
	$(CCOMPL)   /EP /Zc:preprocessor /PD
predef2: A.cpp
	$(COMPL)   -EP -Zc:preprocessor -PD
predef3: A.cpp
	$(COMPL)   -E -dM
predef4: A.cpp
	$(COMPL_O2)   -E
