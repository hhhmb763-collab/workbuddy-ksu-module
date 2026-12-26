FROM ubuntu:24.04
ENV DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      python3 python3-pip ca-certificates tzdata sqlite3 util-linux \
 && rm -rf /var/lib/apt/lists/* /var/cache/apt/archives/*
COPY requirements.txt /tmp/requirements.txt
RUN python3 -m pip install --no-cache-dir --break-system-packages -r /tmp/requirements.txt \
 && rm -rf /tmp/requirements.txt /root/.cache
# Runtime files are supplied per start via proot binds; keep empty targets so the
# bind mounts always have a destination (and no build-host hostname/DNS leaks).
RUN rm -f /etc/hosts /etc/hostname /etc/resolv.conf \
 && : > /etc/hosts && : > /etc/resolv.conf \
 && find / -xdev -name __pycache__ -type d -prune -exec rm -rf {} + 2>/dev/null || true
