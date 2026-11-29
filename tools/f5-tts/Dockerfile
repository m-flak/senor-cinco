# syntax=docker/dockerfile:1
#
# F5-TTS (https://github.com/SWivid/F5-TTS) for AMD GPUs via ROCm 7.2.
# Targets the RX 7600 XT (Navi 33, gfx1102, PCI 1002:7480).
#
# Build (from the project root):
#   docker build -t f5-tts-rocm tools/f5-tts
#
# Check the GPU (Docker Desktop / WSL2, from PowerShell):
#   docker run --rm --device /dev/dxg -v /usr/lib/wsl:/usr/lib/wsl:ro f5-tts-rocm gpu-check
#
# Web UI on http://localhost:7860 (Docker Desktop / WSL2):
#   docker run --rm -it --device /dev/dxg -v /usr/lib/wsl:/usr/lib/wsl:ro `
#     -v f5-tts-models:/root/.cache/huggingface --shm-size 8g `
#     -p 127.0.0.1:7860:7860 f5-tts-rocm
#
# Native Linux: replace the dxg/wsl flags with
#   --device /dev/kfd --device /dev/dri --security-opt seccomp=unconfined
#
# If kernels fail with "invalid device function", add
#   -e HSA_OVERRIDE_GFX_VERSION=11.0.0

FROM ubuntu:24.04

ARG F5_TTS_REF=e37d1844d5f9d0aa3e8f83bdea4ca84728afe3ac
ARG TORCH_VERSION=2.11.0
ARG TORCHCODEC_VERSION=0.11.0
ARG ROCM=rocm7.2

ENV DEBIAN_FRONTEND=noninteractive \
    PIP_NO_CACHE_DIR=1 \
    VIRTUAL_ENV=/opt/venv \
    PATH=/opt/venv/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        build-essential ca-certificates git python3 python3-dev python3-venv \
        ffmpeg libsndfile1 sox libsox-fmt-mp3 \
        libdrm2 libdrm-amdgpu1 libelf1t64 libnuma1 \
    && rm -rf /var/lib/apt/lists/*

# AMD's ROCm-on-WSL bridge. Unused on native Linux.
# 0x7480 ships commented out in dids.conf; without it WSL finds no GPU.
ADD --checksum=sha256:28ded1254811192ebace1f76c0227580184af7b27ab2475fb9728295a702d541 \
    https://github.com/ROCm/librocdxg/releases/download/v1.2.2/rocdxg-roct_1.2.2_amd64.deb /tmp/rocdxg.deb
RUN dpkg -i /tmp/rocdxg.deb \
    && rm /tmp/rocdxg.deb \
    && echo '0x7480,11,0,2' >> /opt/rocm/share/rocdxg/dids.conf \
    && ldconfig

# Torch first, then pin it so F5-TTS's loose "torch>=2.0.0" can't pull in CUDA.
# The CPU torchcodec build only decodes audio; inference still runs on the GPU.
RUN python3 -m venv "$VIRTUAL_ENV" \
    && pip install --upgrade pip \
    && pip install \
        --index-url "https://download.pytorch.org/whl/${ROCM}" \
        --extra-index-url https://pypi.org/simple \
        "torch==${TORCH_VERSION}+${ROCM}" "torchaudio==${TORCH_VERSION}+${ROCM}" \
    && pip install --no-deps \
        --index-url https://download.pytorch.org/whl/cpu \
        "torchcodec==${TORCHCODEC_VERSION}+cpu" \
    && pip freeze | grep -E '^(torch|torchaudio|torchcodec)==' > /opt/torch-pins.txt \
    && test "$(wc -l < /opt/torch-pins.txt)" -eq 3

WORKDIR /workspace/F5-TTS
RUN git init -q . \
    && git remote add origin https://github.com/SWivid/F5-TTS.git \
    && git fetch -q --depth 1 origin "${F5_TTS_REF}" \
    && git checkout -q FETCH_HEAD \
    && git submodule update --init --recursive --depth 1 \
    && SETUPTOOLS_SCM_PRETEND_VERSION=1.2.0 pip install -e . -c /opt/torch-pins.txt

# Memory patches; the greps fail the build if a new F5_TTS_REF changes these lines.
#  - Load weights on the CPU, then move them. Loading straight to the GPU needs
#    large pinned host buffers, which ROCm on WSL refuses (hipErrorOutOfMemory).
#  - Synthesize one text chunk at a time (upstream runs them all in parallel).
#  - Small Whisper batches instead of 128.
RUN f=src/f5_tts/infer/utils_infer.py     && sed -i         -e 's/load_file(ckpt_path, device=device)/load_file(ckpt_path, device="cpu")/'         -e 's/torch.load(ckpt_path, map_location=device, weights_only=True)/torch.load(ckpt_path, map_location="cpu", weights_only=True)/'         -e 's/with ThreadPoolExecutor() as executor:/with ThreadPoolExecutor(max_workers=1) as executor:/'         -e 's/batch_size=128,/batch_size=4,/' "$f"     && grep -q 'load_file(ckpt_path, device="cpu")' "$f"     && grep -q 'map_location="cpu"' "$f"     && grep -q 'ThreadPoolExecutor(max_workers=1)' "$f"     && grep -q 'batch_size=4,' "$f"

COPY --chmod=755 <<'EOF' /usr/local/bin/gpu-check
#!/opt/venv/bin/python
import sys
import torch

print("torch", torch.__version__, "| HIP", torch.version.hip)
print("built for:", " ".join(torch.cuda.get_arch_list()))
if not torch.cuda.is_available():
    sys.exit("FAIL: no GPU visible to ROCm")
print("GPU:", torch.cuda.get_device_name(0))
x = torch.randn(2048, 2048, device="cuda", dtype=torch.float16)
y = (x @ x).float()
if not torch.isfinite(y).all():
    sys.exit("FAIL: GPU returned non-finite values")
print("OK: fp16 matmul ran on the GPU")
EOF

# HSA_ENABLE_DXG_DETECTION: required for WSL on ROCm older than 7.13.
# /usr/lib/wsl/lib is mounted at run time and provides libdxcore.so.
ENV HSA_ENABLE_DXG_DETECTION=1 \
    LD_LIBRARY_PATH=/opt/rocm/lib:/usr/lib/wsl/lib

VOLUME /root/.cache/huggingface
EXPOSE 7860
CMD ["f5-tts_infer-gradio", "--host", "0.0.0.0", "--port", "7860"]
