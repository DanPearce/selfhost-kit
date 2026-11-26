FROM ubuntu:24.04
ARG TARGETARCH
ARG RUNNER_VERSION
ARG RUNNER_SHA256
ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates curl git jq procps tar unzip libicu74 libssl3t64 util-linux \
 && install -m 0755 -d /etc/apt/keyrings \
 && curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc \
 && echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu noble stable" > /etc/apt/sources.list.d/docker.list \
 && apt-get update && apt-get install -y --no-install-recommends docker-ce-cli docker-buildx-plugin docker-compose-plugin \
 && rm -rf /var/lib/apt/lists/*

RUN groupadd --gid 10001 runner && useradd --uid 10001 --gid runner --create-home --shell /bin/bash runner \
 && install -d -o runner -g runner /home/runner/agent /home/runner/state /opt/hostedtoolcache

USER runner
WORKDIR /home/runner/agent
RUN test -n "$RUNNER_VERSION" && test -n "$RUNNER_SHA256" \
 && case "$TARGETARCH" in amd64) cpu=x64 ;; arm64) cpu=arm64 ;; *) exit 1 ;; esac \
 && curl -fsSL -o runner.tgz "https://github.com/actions/runner/releases/download/v${RUNNER_VERSION}/actions-runner-linux-${cpu}-${RUNNER_VERSION}.tar.gz" \
 && printf '%s  runner.tgz\n' "$RUNNER_SHA256" | sha256sum -c - \
 && tar xzf runner.tgz && rm runner.tgz

USER root
COPY --chmod=755 entrypoint.sh /usr/local/bin/selfhost-runner
ENTRYPOINT ["/usr/local/bin/selfhost-runner"]
