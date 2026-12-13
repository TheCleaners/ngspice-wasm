# A clean place to build ngspice-wasm: Emscripten's own image, pinned by
# digest, at the emsdk version build.sh asks for. It has gcc, make, Python 3,
# curl and patch; XSPICE's cmpp, built by the native build, needs bison and
# flex too. docker-build.sh uses it.
FROM emscripten/emsdk:7.0.1@sha256:73aece2e0ab748487945ad117b79fc4d277e9f656e54fc800a9b1a0a6562715b
RUN apt-get update && apt-get install -y --no-install-recommends bison flex && rm -rf /var/lib/apt/lists/*
ENV EMSDK=/emsdk
WORKDIR /work
