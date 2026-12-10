#!/bin/bash
# V6: depthprobe en Linux/Mesa (distro obs-test de WSL, OBS 33 oficial en /usr/local).
# Uso: run_mesa.sh <carpeta del proyecto schnusky-depth> <carpeta maps> <carpeta de trabajo>
# Copia el proyecto a la carpeta de trabajo (fuera de /mnt/c), compila y corre.
SRC=$1
M=$2
W=$3
set -e
mkdir -p "$W"
rm -rf "$W/include" "$W/tests"
cp -r "$SRC/include" "$SRC/tests" "$W/"
cd "$W"
gcc -O2 -o depthprobe tests/depthprobe/main.c -I/usr/local/include/obs -L/usr/local/lib/x86_64-linux-gnu \
	-lobs -lX11 -Wno-deprecated-declarations
set +e
export LD_LIBRARY_PATH=/usr/local/lib/x86_64-linux-gnu
export DISPLAY=${DISPLAY:-:0}
run() {
	echo "### $*"
	./depthprobe -v "$@" 2>err.txt | tail -n +2
	grep -E "failed to read|ERROR|error" err.txt | grep -viE "text for module|DRI3" | head -5
}
run /usr/local "$W/tests/contract_test.shader" "$M"
run -nosize /usr/local "$W/tests/contract_test.shader" "$M"
run /usr/local "$W/tests/depth_test.shader" "$M"
