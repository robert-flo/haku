FROM archlinux:latest

# Privileged systemd sandbox for trying the haku chezmoi source (dotfiles/)
# end-to-end without touching the host. chezmoi, jq, git, base-devel and
# github-cli cover what the runtime and the run_ stages need.
RUN pacman -Syu --noconfirm --needed \
      bash \
      coreutils \
      findutils \
      util-linux \
      systemd \
      acl \
      sudo \
      which \
      git \
      openssh \
      base-devel \
      chezmoi \
      jq \
      python \
      github-cli \
    && pacman -Scc --noconfirm

# Services and mounts that are noisy or useless inside a container.
RUN systemctl mask \
      systemd-remount-fs.service \
      systemd-firstboot.service \
      dev-hugepages.mount \
      sys-fs-fuse-connections.mount \
      systemd-logind.service \
      getty.target \
      console-getty.service \
      systemd-udev-trigger.service \
      systemd-udevd.service \
      systemd-random-seed.service 2>/dev/null || true

# Unprivileged trial user: chezmoi applies to its home and makepkg refuses to
# run as root. Passwordless sudo mirrors what the sudoers stage grants on a
# real workstation.
RUN useradd --create-home --groups wheel tester \
    && printf '%%wheel ALL=(ALL) NOPASSWD: ALL\n' > /etc/sudoers.d/wheel \
    && chmod 0440 /etc/sudoers.d/wheel

# Shared roots from dotfiles/.chezmoidata/storage.yaml. On a real machine the
# shared_dir duo creates them; the runtime expects /zt/.tmp to exist and be
# writable, so the sandbox pre-creates them with tmp-style permissions.
RUN mkdir -p /z /zt/.tmp \
    && chmod 1777 /z /zt /zt/.tmp

# The chezmoi entries reach the runtime through CHEZMOI_SOURCE_DIR/.., so the
# image keeps the repository layout: dotfiles/ plus runtime/, bin/, assets/,
# tests/ and scripts/ as siblings under /opt/haku.
WORKDIR /opt/haku
COPY .chezmoiroot /opt/haku/.chezmoiroot
COPY README.md /opt/haku/README.md
COPY dotfiles /opt/haku/dotfiles
COPY runtime /opt/haku/runtime
COPY session-sync /opt/haku/session-sync
COPY bin /opt/haku/bin
COPY assets /opt/haku/assets
COPY tests /opt/haku/tests
COPY scripts /opt/haku/scripts
COPY tools /opt/haku/tools
COPY Makefile /opt/haku/Makefile
COPY make /opt/haku/make
COPY .github/scripts /opt/haku/.github/scripts
RUN chown -R tester:tester /opt/haku

STOPSIGNAL SIGRTMIN+3
CMD ["/usr/lib/systemd/systemd", "--system"]
