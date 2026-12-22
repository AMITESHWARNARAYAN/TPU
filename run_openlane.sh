#!/usr/bin/env bash
set -e
export PDK_ROOT=/home/amit/.volare
cd /home/amit/asic/experiments/tpu/tpu_v4
docker run --rm --memory=6g --memory-swap=6g \
  -v "/home/amit/asic/experiments/tpu/tpu_v4/openlane/tpu_v4_exact:/design" \
  -v "$PDK_ROOT:$PDK_ROOT:ro" \
  -e PDK_ROOT="$PDK_ROOT" \
  --entrypoint /bin/sh ghcr.io/efabless/openlane2:2.3.10 \
  -c 'openlane --flow Classic --pdk sky130A --pdk-root "$PDK_ROOT" --run-tag run_tpu_v4_clean -j 6 /design/config.json'

