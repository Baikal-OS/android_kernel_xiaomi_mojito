#! /bin/bash

#
# Script for building Android arm64 Kernel (mojito) + LTO support
#

# Install required packages (sekali saja, bisa dihapus kalau sudah punya)
sudo apt-get update
sudo apt-get install -y bc cpio ccache gcc-aarch64-linux-gnu binutils-aarch64-linux-gnu \
    build-essential flex bison libelf-dev libssl-dev python3 lld curl git

# --- Variabel umum ---
KERNEL_DIR=$PWD
IMG_DIR="$KERNEL_DIR"/out/arch/arm64/boot
DEFCONFIG=vendor/mojito_defconfig
export KBUILD_BUILD_USER="OliverSyx"
COMPILER=clang
DISTRO=$(source /etc/os-release && echo ${NAME})
PROCS=$(nproc --all)
export PROCS
DATE=$(TZ=Asia/Jakarta date)
ZIP_DATE=$(TZ=Asia/Jakarta date +"%Y%m%d-%H%M")
BRANCH=$(git rev-parse --abbrev-ref HEAD)
export BRANCH
KERVER=$(make kernelversion)
COMMIT_HEAD=$(git log --oneline -1)

# --- Cek lingkungan ---
if [[ -d "/drone/src" || -d "/root/project" ]]; then
    echo "Detected CI dir"
    export LOCALBUILD=0
    export KBUILD_BUILD_VERSION="1"
else
    echo "Detected local dir"
    export LOCALBUILD=1
fi

# --- Fungsi pendukung ---
cfg_changes() {
    if [ $COMPILER == "clang" ]; then
        # Disable GCC-specific LTO
        sed -i 's/CONFIG_LTO_GCC=y/# CONFIG_LTO_GCC is not set/g' arch/arm64/configs/vendor/mojito_defconfig
        sed -i 's/CONFIG_GCC_GRAPHITE=y/# CONFIG_GCC_GRAPHITE is not set/g' arch/arm64/configs/vendor/mojito_defconfig

        # Force Full LTO
        echo ">>> Enabling Full LTO"
        sed -i 's/# CONFIG_LTO_CLANG is not set/CONFIG_LTO_CLANG=y/g' arch/arm64/configs/vendor/mojito_defconfig
        sed -i 's/CONFIG_THINLTO=y/# CONFIG_THINLTO is not set/g' arch/arm64/configs/vendor/mojito_defconfig
    fi
}

enable_boot_clock() {
    sed -i 's/CONFIG_MSM_CAMERA_BOOTCLOCK_TIMESTAMP is not set/CONFIG_MSM_CAMERA_BOOTCLOCK_TIMESTAMP=y/g' \
        arch/arm64/configs/vendor/mojito_defconfig
}

clone() {
    git clone --depth=1 https://github.com/fiqri19102002/AnyKernel3.git -b mojito
    if [ $COMPILER == "clang" ]; then
        git clone --depth=1 https://github.com/OliverSyx/proton-clang.git clang
        TC_DIR=$KERNEL_DIR/clang
        KBUILD_COMPILER_STRING=$("$TC_DIR"/bin/clang --version | head -n 1)
        PATH=$TC_DIR/bin/:$PATH
    fi
    export PATH KBUILD_COMPILER_STRING
}

# --- Tambahan KernelSU auto-setup ---
setup_kernelsu() {
    echo ">>> Setup and apply patch KernelSU"
    if ! [ -d "$KERNEL_DIR"/KernelSU ]; then
        curl -LSs "https://raw.githubusercontent.com/SukiSU-Ultra/SukiSU-Ultra/main/kernel/setup.sh" | bash -s susfs-main
        if [ -d "$KERNEL_DIR"/KernelSU ]; then
            git apply KernelSU.patch || echo "Warning: KernelSU.patch not found or failed"
        fi
    fi
}

compile() {
    echo "Starting compilation..."
    make O=out "$DEFCONFIG"
    BUILD_START=$(date +"%s")
    if [ $COMPILER == "clang" ]; then
        make -j"$PROCS" O=out \
            CROSS_COMPILE=aarch64-linux-gnu- \
            LLVM=1 LLVM_IAS=1
    fi
    BUILD_END=$(date +"%s")
    DIFF=$((BUILD_END - BUILD_START))
    if [ -f "$IMG_DIR"/Image ]; then
        echo "Build finished in $DIFF seconds"
    else
        echo "Build failed!"
        exit 1
    fi
}

gen_zip() {
    ZIP_NAME=$1
    cd AnyKernel3 || exit
    rm -rf dtb dtbo.img Image *.zip
    cd ..
    cat "$IMG_DIR"/dts/qcom/sm6150.dtb > AnyKernel3/dtb
    mv "$IMG_DIR"/dtbo.img AnyKernel3/dtbo.img
    mv "$IMG_DIR"/Image AnyKernel3/Image
    cd AnyKernel3 || exit
    zip -r9 "$ZIP_NAME" * -x .git README.md *.zip
    cd ..
}

# --- Build alur ---
# Force BC variant with Full LTO
echo ">>> Building Boot Clock variant with Full LTO"
LTO_MODE="full"

clone
setup_kernelsu

enable_boot_clock
cfg_changes
ZIP_BC="STRIX-mojito-ksu-bc-full-lto-$ZIP_DATE.zip"
compile
gen_zip "$ZIP_BC"

echo ">>> Build completed: $ZIP_BC"
