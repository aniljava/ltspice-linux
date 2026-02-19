FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive

RUN dpkg --add-architecture i386 && \
    apt-get update

RUN apt-get install -y wget

RUN dpkg --add-architecture i386 && \
    mkdir -pm755 /etc/apt/keyrings && \
    wget -O /etc/apt/keyrings/winehq-archive.key https://dl.winehq.org/wine-builds/winehq.key && \
    wget -NP /etc/apt/sources.list.d/ https://dl.winehq.org/wine-builds/ubuntu/dists/jammy/winehq-jammy.sources

RUN apt-get update

RUN apt-get install -y \
    wget unzip \
    fuse \
    desktop-file-utils \
    git build-essential \
    zsync \
    python3 \
    libfuse2 \
    file \
    squashfs-tools \
    xvfb

# Install AppImage tools
RUN wget https://github.com/AppImage/AppImageKit/releases/download/continuous/appimagetool-x86_64.AppImage \
    -O /usr/local/bin/appimagetool && \
    chmod +x /usr/local/bin/appimagetool
RUN mkdir /workspace

# Get AppImage runtime
RUN wget https://github.com/AppImage/AppImageKit/releases/download/continuous/runtime-x86_64 \
     -O /workspace/runtime-x86_64 && \
    chmod +x /workspace/runtime-x86_64

# Download LTspice MSI installer (MSI supports proper silent install via msiexec /qn)
RUN wget -O /tmp/LTspice64.msi \
    https://ltspice.analog.com/software/LTspice64.msi

RUN apt-get install -y --install-recommends winehq-stable




RUN mkdir -p /usr/share/wine/mono/
RUN wget https://dl.winehq.org/wine/wine-mono/10.4.1/wine-mono-10.4.1-x86.msi -O /usr/share/wine/mono/wine-mono-10.4.1-x86.msi

RUN apt-get install -y winetricks


WORKDIR /workspace