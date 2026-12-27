# Builds the worker with the Blood toolchain, then ships only the binary and a browser.

FROM debian:trixie-slim AS build
# Keep in step with `toolchain` in package.blood.
ARG BLOOD_VERSION=0.0.25
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl clang git lld xz-utils \
    && rm -rf /var/lib/apt/lists/*
RUN curl -fsSLO "https://raw.githubusercontent.com/anomalyco/blood/v${BLOOD_VERSION}/tools/install/install.sh" \
    && sh install.sh --version "${BLOOD_VERSION}" \
    && rm install.sh
ENV PATH=/root/.blood/bin:$PATH
WORKDIR /app
COPY package.blood package.lock ./
COPY src ./src
RUN blood pkg fetch && blood build --release -o /out/kubera-updater

FROM debian:trixie-slim
# The worker drives this Chromium over the DevTools protocol. Fonts give the pages real
# text metrics; ca-certificates is what the worker's own HTTPS calls to Kubera trust.
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates chromium fonts-liberation \
    && rm -rf /var/lib/apt/lists/* \
    && useradd --create-home --uid 1000 worker
# Chromium's sandbox cannot start inside an unprivileged container.
ENV BROWSER_HEADLESS=true \
    BROWSER_NO_SANDBOX=true \
    BROWSER_PATH=/usr/bin/chromium
COPY --from=build /out/kubera-updater /usr/local/bin/kubera-updater
USER worker
WORKDIR /home/worker
CMD ["kubera-updater"]
