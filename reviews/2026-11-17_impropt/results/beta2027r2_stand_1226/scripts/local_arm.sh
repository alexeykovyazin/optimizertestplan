#!/bin/bash
# arm.sh <label> <root letter> <port> <affinity> <list> <tag> <limit> <rounds> [VAR=val ...]: one research arm
L=$1; X=$2; P=$3; A=$4; LIST=$5; T=$6; M=$7; N=$8; shift 8
for v in "$@"; do export "$v"; done
export B27_ARM=$L B27_ROOT=betaR$X B27_PORT=$P B27_AFF=$A
for r in $(seq 1 $N); do python b27_ver.py $LIST $T $L $r $M; done > out/${T}_$L.txt 2>&1; echo "$L done"
