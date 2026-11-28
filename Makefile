SRC_DIR = src
VDP_DIR = $(SRC_DIR)/vdp
MEMMAP_DIR = $(SRC_DIR)/memmap
DISK_DIR = $(SRC_DIR)/disk
DISK_9SCDRV_DIR = $(DISK_DIR)/9scdrv
PERIPHERAL_DIR = $(SRC_DIR)/peripheral
UTHASH_DIR = $(SRC_DIR)/submodules/uthash/src

ASMINC_DIR = $(SRC_DIR)/include

# Z80 (R800) をエミュレートする CPU コアの選択
#   classic : 従来のコア (src/ms_R800_30.has, ms_R800_flag.has)。MC68030 以降が必要
#   miyu    : みゆさん (miyu-rose) による MC68000 対応・高速化版 (src/ms_R800_00.has)。
#             MC68000 でも動く。詳しくは doc/verify-mc68000.md
# 例: make CPU_CORE=miyu
CPU_CORE ?= classic
ifeq ($(CPU_CORE),classic)
CORE_OBJ_NAMES = ms_R800_30 ms_R800_flag
CORE_DEFINE = CPU_CORE_CLASSIC
EXE_NAME = ms
else ifeq ($(CPU_CORE),miyu)
CORE_OBJ_NAMES = ms_R800_00
CORE_DEFINE = CPU_CORE_MIYU
EXE_NAME = ms_miyu
else
$(error CPU_CORE=$(CPU_CORE) は未知のコアです (classic, miyu のいずれかを指定してください))
endif

# コアごとにオブジェクトの置き場所を分ける (条件アセンブル・条件コンパイルの結果が違うため)
ifeq ($(CPU_CORE),classic)
BUILD_DIR = build
else
BUILD_DIR = build/$(CPU_CORE)
endif
EXE_DIR = exe

# 環境依存の設定は以下の順で読み込む。いずれも任意で、環境変数や
# make HAS060=... でも上書きできる (?= を使っているため)。
#   ~/.human68k.mk : マシン共通のツールチェーン設定
#   local.mk       : このリポジトリ固有の設定 (.gitignore 済み)
# 設定例は local.mk.example を参照。
-include $(HOME)/.human68k.mk
-include local.mk

# HAS060.X は同梱できないので、各自の環境に合わせてパスを指定する
HAS060 ?= $(HOME)/work/XEiJ/HFS/prog/HAS/HAS060.X

# ビルド結果を追加でコピーしたい場所 (XEiJ の HFS フォルダなど)。空ならコピーしない
INSTALL_DIR ?=

# make sd の転送先になる SD カードのボリューム
SD_VOLUME ?=

CROSS = m68k-xelf-
CC = $(CROSS)gcc
#AS = $(CROSS)as
AS = run68 $(HAS060)
LD = $(CROSS)gcc

CFLAGS = -g -std=gnu90 -c -m68000 -O3 -finput-charset=UTF-8 -fexec-charset=CP932 -I${UTHASH_DIR} -D$(CORE_DEFINE)
CFLAGS_DEBUG = -g -std=gnu90 -c -m68000 -DDEBUG -finput-charset=UTF-8 -fexec-charset=CP932 -I${UTHASH_DIR} -D$(CORE_DEFINE)
KPCHK_OBJ = $(DISK_9SCDRV_DIR)/_X_KPCHK_elf.o
LDFLAGS = -lm -lbas -liocs -ldos -Wl,-e,msboot_start
#LDFLAGS = src/disk/9scdrv/_X_KPCHK_elf.o -lm -lbas -liocs -ldos
#GCC_OPTS = -c -O -g -finput-charset=UTF-8 -fexec-charset=CP932

#LD = m68k-xelf-ld.x
#LD_OPTS = -L $(HOME)/work/XEiJ/HFS/XGCC/LIB/

# 検証用の条件アセンブル指定を外から渡すための枠
# 例: make ASEXTRA='-s CHECKVKIND'
ASEXTRA ?=

ASFLAGS = -i $(SRC_DIR) -i $(ASMINC_DIR) -i $(VDP_DIR) -i $(MEMMAP_DIR) -i ${DISK_DIR} -i ${PERIPHERAL_DIR} -w0 -s $(CORE_DEFINE) $(ASEXTRA)
ASFLAGS_DEBUG = -d -s DEBUG $(ASFLAGS)

# ソースを探索するディレクトリ (vpath でサブフォルダごとの重複ルールを1組にまとめる)
SRC_DIRS = $(SRC_DIR) $(VDP_DIR) $(MEMMAP_DIR) $(DISK_DIR) $(DISK_9SCDRV_DIR) $(PERIPHERAL_DIR)
vpath %.c $(SRC_DIRS)
vpath %.has $(SRC_DIRS)

# ヘッダを更新したら全オブジェクトを作り直す (依存指定を簡潔にするため一括)
HEADERS = $(wildcard $(SRC_DIR)/*.h $(VDP_DIR)/*.h $(MEMMAP_DIR)/*.h $(DISK_DIR)/*.h $(DISK_9SCDRV_DIR)/*.h $(PERIPHERAL_DIR)/*.h)

# アセンブラソースは UTF-8 で管理し、HAS060 が要求する SJIS(CP932) に変換した
# シャドウツリー ($(ASMSRC_DIR)) を作ってからアセンブルする。.include も元のパス
# 基準で読まれるため、ディレクトリ構造ごと複製する。
# (macOS の iconv は CP932 変換が不安定なため Python の cp932 コーデックを使用)
UTF8TOCP932 = python3 -c 'import sys;sys.stdout.buffer.write(open(sys.argv[1],encoding="utf-8").read().encode("cp932"))'
ASMSRC_DIR = $(BUILD_DIR)/asmsrc
ASM_SOURCES = $(shell find $(SRC_DIR) -type f \( -name '*.has' -o -name '*.mac' -o -name '*.MAC' -o -name '*.equ' \))
ASM_STAMP = $(ASMSRC_DIR)/.stamp

# 選択した CPU コアのオブジェクト
CORE_OBJS = $(patsubst %,$(BUILD_DIR)/%_mac.o,$(CORE_OBJ_NAMES))
CORE_OBJS_DEBUG = $(patsubst %,$(BUILD_DIR)/%_mac_d.o,$(CORE_OBJ_NAMES))

# オブジェクトファイルのリストを変数にまとめる
OBJS =	$(BUILD_DIR)/msboot_mac.o \
		$(BUILD_DIR)/ms.o \
		$(CORE_OBJS) \
		$(BUILD_DIR)/ms_iomap.o \
		$(BUILD_DIR)/ms_iomap_mac.o \
		$(BUILD_DIR)/ms_sysvalue_mac.o \
		$(BUILD_DIR)/ms_sub_mac.o \
		$(BUILD_DIR)/ms_peripherals_mac.o \
		$(BUILD_DIR)/ms_rtc.o \
		$(BUILD_DIR)/ms_psg.o \
		$(BUILD_DIR)/ms_psg_mac.o \
		$(BUILD_DIR)/ms_psg_joy.o \
		$(BUILD_DIR)/ms_psg_joy_mac.o \
		$(BUILD_DIR)/ms_kanjirom12.o \
		$(BUILD_DIR)/ms_kanjirom_alt.o \
		$(BUILD_DIR)/ms_memmap.o \
		$(BUILD_DIR)/ms_memmap_mac.o \
		$(BUILD_DIR)/ms_memmap_util.o \
		$(BUILD_DIR)/ms_memmap_driver.o \
		$(BUILD_DIR)/ms_memmap_NOTHING.o \
		$(BUILD_DIR)/ms_memmap_MAINRAM.o \
		$(BUILD_DIR)/ms_memmap_NORMALROM.o \
		$(BUILD_DIR)/ms_memmap_MIRROREDROM.o \
		$(BUILD_DIR)/ms_memmap_MEGAROM_GENERIC_8K.o \
		$(BUILD_DIR)/ms_memmap_MEGAROM_ASCII_8K.o \
		$(BUILD_DIR)/ms_memmap_MEGAROM_KONAMI.o \
		$(BUILD_DIR)/ms_memmap_MEGAROM_KONAMI_SCC.o \
		$(BUILD_DIR)/ms_memmap_PAC.o \
		$(BUILD_DIR)/ms_memmap_ESE_RAM.o \
		$(BUILD_DIR)/ms_memmap_ESE_SCC.o \
		$(BUILD_DIR)/ms_vdp.o \
		$(BUILD_DIR)/ms_vdp_mac.o \
		$(BUILD_DIR)/ms_vdp_sprite.o \
		$(BUILD_DIR)/ms_vdp_command.o \
		$(BUILD_DIR)/ms_vdp_mode_DEFAULT.o \
		$(BUILD_DIR)/ms_vdp_mode_TEXT1.o \
		$(BUILD_DIR)/ms_vdp_mode_TEXT2.o \
		$(BUILD_DIR)/ms_vdp_mode_MULTICOLOR.o \
		$(BUILD_DIR)/ms_vdp_mode_GRAPHIC1.o \
		$(BUILD_DIR)/ms_vdp_mode_GRAPHIC2.o \
		$(BUILD_DIR)/ms_vdp_mode_GRAPHIC3.o \
		$(BUILD_DIR)/ms_vdp_mode_GRAPHIC4.o \
		$(BUILD_DIR)/ms_vdp_mode_GRAPHIC5.o \
		$(BUILD_DIR)/ms_vdp_mode_GRAPHIC6.o \
		$(BUILD_DIR)/ms_vdp_mode_GRAPHIC7.o \
		$(BUILD_DIR)/ms_vdp_mode_SCREEN10.o \
		$(BUILD_DIR)/ms_vdp_mode_SCREEN12.o \
		$(BUILD_DIR)/ms_disk_media.o \
		$(BUILD_DIR)/ms_disk_media_sectorbase.o \
		$(BUILD_DIR)/ms_disk_media_dskformat.o \
		$(BUILD_DIR)/ms_disk_media_9scdrv.o \
		$(BUILD_DIR)/ms_disk_container.o \
		$(BUILD_DIR)/ms_disk_drive.o \
		$(BUILD_DIR)/ms_disk_drive_floppy.o \
		$(BUILD_DIR)/ms_disk_controller_TC8566AF.o \
		$(BUILD_DIR)/ms_disk_bios_Panasonic.o \
		$(BUILD_DIR)/ms_disk_controller_WD2793.o \
		$(BUILD_DIR)/ms_disk_bios_Sony.o \
		$(BUILD_DIR)/ms_disk_9scdrv.o \
		$(BUILD_DIR)/ms_disk_9scdrv_mac.o

OBJS_DEBUG = $(BUILD_DIR)/msboot_mac.o \
		$(BUILD_DIR)/ms_d.o \
		$(CORE_OBJS_DEBUG) \
		$(BUILD_DIR)/ms_iomap_d.o \
		$(BUILD_DIR)/ms_iomap_mac_d.o \
		$(BUILD_DIR)/ms_sysvalue_mac_d.o \
		$(BUILD_DIR)/ms_sub_mac_d.o \
		$(BUILD_DIR)/ms_trap_mac_d.o \
		$(BUILD_DIR)/ms_peripherals_mac_d.o \
		$(BUILD_DIR)/ms_rtc_d.o \
		$(BUILD_DIR)/ms_psg_d.o \
		$(BUILD_DIR)/ms_psg_mac_d.o \
		$(BUILD_DIR)/ms_psg_joy_d.o \
		$(BUILD_DIR)/ms_psg_joy_mac_d.o \
		$(BUILD_DIR)/ms_kanjirom12_d.o \
		$(BUILD_DIR)/ms_kanjirom_alt_d.o \
		$(BUILD_DIR)/ms_memmap_d.o \
		$(BUILD_DIR)/ms_memmap_mac_d.o \
		$(BUILD_DIR)/ms_memmap_util_d.o \
		$(BUILD_DIR)/ms_memmap_driver_d.o \
		$(BUILD_DIR)/ms_memmap_NOTHING_d.o \
		$(BUILD_DIR)/ms_memmap_MAINRAM_d.o \
		$(BUILD_DIR)/ms_memmap_NORMALROM_d.o \
		$(BUILD_DIR)/ms_memmap_MIRROREDROM_d.o \
		$(BUILD_DIR)/ms_memmap_MEGAROM_GENERIC_8K_d.o \
		$(BUILD_DIR)/ms_memmap_MEGAROM_ASCII_8K_d.o \
		$(BUILD_DIR)/ms_memmap_MEGAROM_KONAMI_d.o \
		$(BUILD_DIR)/ms_memmap_MEGAROM_KONAMI_SCC_d.o \
		$(BUILD_DIR)/ms_memmap_PAC_d.o \
		$(BUILD_DIR)/ms_memmap_ESE_RAM_d.o \
		$(BUILD_DIR)/ms_memmap_ESE_SCC_d.o \
		$(BUILD_DIR)/ms_vdp_d.o \
		$(BUILD_DIR)/ms_vdp_mac_d.o \
		$(BUILD_DIR)/ms_vdp_sprite_d.o \
		$(BUILD_DIR)/ms_vdp_command_d.o \
		$(BUILD_DIR)/ms_vdp_mode_DEFAULT_d.o \
		$(BUILD_DIR)/ms_vdp_mode_TEXT1_d.o \
		$(BUILD_DIR)/ms_vdp_mode_TEXT2_d.o \
		$(BUILD_DIR)/ms_vdp_mode_MULTICOLOR_d.o \
		$(BUILD_DIR)/ms_vdp_mode_GRAPHIC1_d.o \
		$(BUILD_DIR)/ms_vdp_mode_GRAPHIC2_d.o \
		$(BUILD_DIR)/ms_vdp_mode_GRAPHIC3_d.o \
		$(BUILD_DIR)/ms_vdp_mode_GRAPHIC4_d.o \
		$(BUILD_DIR)/ms_vdp_mode_GRAPHIC5_d.o \
		$(BUILD_DIR)/ms_vdp_mode_GRAPHIC6_d.o \
		$(BUILD_DIR)/ms_vdp_mode_GRAPHIC7_d.o \
		$(BUILD_DIR)/ms_vdp_mode_SCREEN10_d.o \
		$(BUILD_DIR)/ms_vdp_mode_SCREEN12_d.o \
		$(BUILD_DIR)/ms_disk_media_d.o \
		$(BUILD_DIR)/ms_disk_media_sectorbase_d.o \
		$(BUILD_DIR)/ms_disk_media_dskformat_d.o \
		$(BUILD_DIR)/ms_disk_media_9scdrv_d.o \
		$(BUILD_DIR)/ms_disk_container_d.o \
		$(BUILD_DIR)/ms_disk_drive_d.o \
		$(BUILD_DIR)/ms_disk_drive_floppy_d.o \
		$(BUILD_DIR)/ms_disk_controller_TC8566AF_d.o \
		$(BUILD_DIR)/ms_disk_bios_Panasonic_d.o \
		$(BUILD_DIR)/ms_disk_controller_WD2793_d.o \
		$(BUILD_DIR)/ms_disk_bios_Sony_d.o \
		$(BUILD_DIR)/ms_disk_9scdrv_d.o \
		$(BUILD_DIR)/ms_disk_9scdrv_mac_d.o

all: check-cpu update_version copy_to_target_all

# CPU コア以外の .has が 68000 で動くこと (68020 以降の CPU 指定が紛れ込んでいないこと) を検査する。
# 従来のコア (classic) は 68030 専用なので対象外にする。
# grep -a は必須。付けないと CP932 の文字を含むファイルがバイナリ扱いされ検出できない。
CHECK_CPU_EXCLUDE = $(SRC_DIR)/ms_R800_30.has $(SRC_DIR)/ms_R800_flag.has
check-cpu:
	@ng=0; \
	for f in `find $(SRC_DIR) -name '*.has' -not -path '*/experiment/*'`; do \
	    case " $(CHECK_CPU_EXCLUDE) " in *" $$f "*) continue ;; esac ; \
	    grep -ail '\.cpu[[:space:]]*68000' $$f > /dev/null \
	      || { echo "$$f : .cpu 68000 の指定がありません" ; ng=1 ; } ; \
	    grep -ail -e '\.cpu[[:space:]]*680[1-9]0' -e '^[[:space:]]*\.680[1-9]0' $$f > /dev/null \
	      && { echo "$$f : 68020以降のCPU指定が残っています" ; ng=1 ; } ; \
	done ; \
	[ $$ng -eq 0 ] || exit 1
	@echo "CPU指定OK"

update_version:
	@./update_version.sh

debug: copy_to_target_debug

.PHONY: test check-cpu
# roms/ を相対パスで開くため superzazu-z80 ディレクトリで実行する
test: test/z80test/exe/ms_z80_tests.x
	cd test/z80test/superzazu-z80 ; run68 ../exe/ms_z80_tests.x

$(BUILD_DIR):
	mkdir -p $(BUILD_DIR)

copy_to_target_all: copy_to_target copy_to_target_debug

# 実行ファイルはコアごとに名前を変える (classic: ms.x / ms_debug.x、miyu: ms_miyu.x / ms_miyu_debug.x)
copy_to_target: ${BUILD_DIR} ${BUILD_DIR}/ms.x
	cp ${BUILD_DIR}/ms.x ${EXE_DIR}/$(EXE_NAME).x
	cp ${BUILD_DIR}/ms.x.elf ${EXE_DIR}/$(EXE_NAME).x.elf
	$(if $(INSTALL_DIR),cp ${BUILD_DIR}/ms.x $(INSTALL_DIR)/$(EXE_NAME).x)

copy_to_target_debug: ${BUILD_DIR} ${BUILD_DIR}/ms_debug.x
	cp ${BUILD_DIR}/ms_debug.x ${EXE_DIR}/$(EXE_NAME)_debug.x
	cp ${BUILD_DIR}/ms_debug.x.elf ${EXE_DIR}/$(EXE_NAME)_debug.x.elf
	$(if $(INSTALL_DIR),cp ${BUILD_DIR}/ms_debug.x $(INSTALL_DIR)/$(EXE_NAME)_debug.x)

$(SRC_DIR)/ms.h: $(SRC_DIR)/../version.h
	touch $(SRC_DIR)/ms.h

${BUILD_DIR}/ms.x: $(OBJS) $(KPCHK_OBJ)
	$(LD) -o $@ $^ $(LDFLAGS) 

${BUILD_DIR}/ms_debug.x: $(OBJS_DEBUG) $(KPCHK_OBJ)
	$(LD) -o $@ $^ $(LDFLAGS) 

# --- C ソース (全サブフォルダ共通。vpath でソースを探索) ---
${BUILD_DIR}/%.o: %.c $(HEADERS)
	$(CC) $(CFLAGS) $< -o $@

${BUILD_DIR}/%_d.o: %.c $(HEADERS)
	$(CC) $(CFLAGS_DEBUG) $< -o $@

# リンクに使う _X_KPCHK_elf.o は、同梱の X68000 形式オブジェクトから変換して作る
$(KPCHK_OBJ): $(DISK_9SCDRV_DIR)/_X_KPCHK.O
	x68k2elf.py $< $@

# --- アセンブラソース (CP932 シャドウツリーを作ってからアセンブル) ---
# 全アセンブラソースを CP932 に変換して $(ASMSRC_DIR)/ にツリー複製する
$(ASM_STAMP): $(ASM_SOURCES)
	@rm -rf $(ASMSRC_DIR)
	@set -e; for f in $(ASM_SOURCES); do \
		mkdir -p "$(ASMSRC_DIR)/$$(dirname $$f)"; \
		$(UTF8TOCP932) "$$f" > "$(ASMSRC_DIR)/$$f"; \
	done
	@mkdir -p $(ASMSRC_DIR)
	@touch $@

# HAS060.X のパスが違うと HAS の usage が延々流れるだけで原因が分かりにくいため、
# アセンブルの前に存在確認する
.PHONY: check-has060
check-has060:
	@test -f "$(HAS060)" || { \
		echo "エラー: HAS060.X が見つかりません: $(HAS060)"; \
		echo "       local.mk (local.mk.example を参照) か環境変数 HAS060 で指定してください"; \
		exit 1; \
	}

# シャドウツリー内でアセンブルする (cd するので include の相対解決も従来どおり)
${BUILD_DIR}/%_mac.o: %.has $(ASM_STAMP) | check-has060
	cd $(ASMSRC_DIR) && $(AS) $(ASFLAGS) $< -o $(notdir $@).tmp
	x68k2elf.py $(ASMSRC_DIR)/$(notdir $@).tmp $@
	rm $(ASMSRC_DIR)/$(notdir $@).tmp

${BUILD_DIR}/%_mac_d.o: %.has $(ASM_STAMP) | check-has060
	cd $(ASMSRC_DIR) && $(AS) $(ASFLAGS_DEBUG) $< -o $(notdir $@).tmp
	x68k2elf.py $(ASMSRC_DIR)/$(notdir $@).tmp $@
	rm $(ASMSRC_DIR)/$(notdir $@).tmp

# exe/ の .x を SD カードにコピーして取り出す (転送先は local.mk の SD_VOLUME)
.PHONY: sd
sd:
	@test -n "$(SD_VOLUME)" || { \
		echo "エラー: SD_VOLUME が設定されていません"; \
		echo "       local.mk (local.mk.example を参照) で指定してください"; \
		exit 1; \
	}
	@test -d "$(SD_VOLUME)" || { \
		echo "エラー: ボリュームが見つかりません: $(SD_VOLUME)"; \
		exit 1; \
	}
	cp $(EXE_DIR)/$(EXE_NAME).x "$(SD_VOLUME)"
	cp $(EXE_DIR)/$(EXE_NAME)_debug.x "$(SD_VOLUME)"
	diskutil eject "$(SD_VOLUME)"

# Test program
test/z80test/exe/ms_z80_tests.x:
	make -C test/z80test

clean:
	rm -rf $(BUILD_DIR)
	make -C test/z80test clean
