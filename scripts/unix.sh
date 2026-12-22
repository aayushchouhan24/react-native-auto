#!/bin/bash
set -euo pipefail

# avdmanager would save virtual devices in this folder, where the emulator does not look.
unset XDG_CONFIG_HOME

tools_major=20
linux_jdk="$HOME/.local/share/jdk-17"
shell_name="$(basename "${SHELL:-bash}")"

fail() {
    echo "$1" >&2
    exit 1
}

if [ "$(uname -s)" = "Darwin" ]; then
    os="mac"
    default_sdk="$HOME/Library/Android/sdk"
else
    os="linux"
    default_sdk="$HOME/Android/Sdk"
    [ "$(uname -m)" = "x86_64" ] || fail "Google ships the Android SDK for Linux on x86_64 only. This machine is $(uname -m)."
    for tool in curl unzip tar; do
        command -v "$tool" >/dev/null || fail "Install $tool with your package manager, then run this again. On Ubuntu or Debian: sudo apt install $tool"
    done
fi
tools_url="https://dl.google.com/android/repository/commandlinetools-${os}-14742923_latest.zip"

case "$shell_name" in
    zsh) rc="$HOME/.zshrc" ;;
    bash)
        if [ "$os" = "linux" ]; then
            rc="$HOME/.bashrc"
        else
            # macOS bash reads only the first of these, so a new .bash_profile would hide the others.
            rc="$HOME/.bash_profile"
            for file in "$HOME/.bash_profile" "$HOME/.bash_login" "$HOME/.profile"; do
                if [ -f "$file" ]; then rc="$file"; break; fi
            done
        fi ;;
    *) rc="$HOME/.profile" ;;
esac

# uname reports x86_64 when Node runs under Rosetta, so ask the hardware.
if [ "$(sysctl -n hw.optional.arm64 2>/dev/null || true)" = "1" ]; then
    abi="arm64-v8a"
else
    abi="x86_64"
fi
system_image="system-images;android-37.0;default;$abi"

append_to_rc() {
    # The leading newline protects a last line that has no line ending.
    printf '\n%s\n' "$1" >> "$rc"
}

# Only the last assignment in the file counts, so an earlier match is not enough.
set_in_rc() {
    local line="export $1=\"$2\""
    if [ "$(grep -E "^[[:space:]]*(export[[:space:]]+)?$1=" "$rc" 2>/dev/null | tail -n 1 || true)" != "$line" ]; then
        append_to_rc "$line"
        rc_changed=1
    fi
}

find_brew() {
    command -v brew || ls /opt/homebrew/bin/brew /usr/local/bin/brew 2>/dev/null | head -n 1
}

# Runs the JDK, because a damaged one can still have all its files.
is_jdk17() {
    local output
    output="$("$1/bin/javac" -version 2>&1)" && grep -qE '^javac 17([.]|$)' <<< "$output"
}

find_jdk17() {
    local path
    for path in "${JAVA_HOME:-}" "$linux_jdk" /Library/Java/JavaVirtualMachines/*/Contents/Home /usr/lib/jvm/*; do
        if [ -n "$path" ] && is_jdk17 "$path"; then
            echo "$path"
            return
        fi
    done
}

tools_work() {
    local output major
    output="$("$1/bin/sdkmanager" --version 2>/dev/null)" || return 1
    major="$(grep -oE '^[0-9]+' <<< "$output" | tail -n 1 || true)"
    [ -n "$major" ] && [ "$major" -ge "$tools_major" ]
}

adb_works() {
    local output
    output="$("$ANDROID_HOME/platform-tools/adb" --version 2>&1 || true)"
    grep -q 'Android Debug Bridge' <<< "$output"
}

emulator_works() {
    local output
    output="$("$ANDROID_HOME/emulator/emulator" -version 2>&1 || true)"
    grep -q 'emulator version' <<< "$output"
}

can_write() {
    mkdir -p "$1" 2>/dev/null && [ -w "$1" ]
}

install_packages() {
    sdkmanager "$@" && return
    echo "Install failed. Trying once more..."
    sdkmanager "$@" || fail "Android SDK package install failed. Check your disk space and internet or proxy, then run this again."
}

install_mac_packages() {
    local brew_bin installer
    brew_bin="$(find_brew || true)"
    if [ -z "$brew_bin" ]; then
        installer="$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
        /bin/bash -c "$installer"
        brew_bin="$(find_brew || true)"
        [ -n "$brew_bin" ] || fail "Homebrew install failed."
        append_to_rc "eval \"\$($brew_bin shellenv)\""
    fi
    eval "$("$brew_bin" shellenv)"

    if command -v watchman >/dev/null; then return; fi
    if [ "$(brew --prefix)" != /opt/homebrew ]; then
        # Homebrew has no prebuilt packages for Intel, and compiling Watchman there takes hours.
        echo "Skipping Watchman, which is optional, because Homebrew would compile it from source on this Mac."
    else
        brew install watchman || echo "Watchman did not install. It is optional, so the setup continues."
    fi
}

install_mac_jdk() {
    # A plain install does nothing when Homebrew already lists a damaged copy.
    if brew list --cask zulu@17 >/dev/null 2>&1; then
        brew reinstall --cask zulu@17
    else
        brew install --cask zulu@17
    fi
}

install_linux_jdk() {
    curl -fL --retry 3 --progress-bar -o "$stage/jdk.tar.gz" https://aka.ms/download-jdk/microsoft-jdk-17-linux-x64.tar.gz
    rm -rf "$linux_jdk"
    mkdir -p "$linux_jdk"
    tar -xzf "$stage/jdk.tar.gz" -C "$linux_jdk" --strip-components=1
}

stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT

printf '\n[1/4] JDK 17\n'
curl -sfIL --retry 2 -m 30 https://dl.google.com/android/repository/repository2-3.xml >/dev/null \
    || fail "Cannot reach dl.google.com. Check your internet connection, firewall or proxy, then run this again."
if [ "$os" = "linux" ] && [ ! -w /dev/kvm ]; then
    if [ -e /dev/kvm ]; then
        echo "Warning: you cannot use /dev/kvm, so the emulator will not start. Run this, then log out and in: sudo usermod -aG kvm \$USER"
    else
        echo "Warning: KVM is off, so the emulator will not start. Turn on virtualization in your BIOS. A connected phone works without it."
    fi
fi
if [ "$os" = "mac" ]; then install_mac_packages; fi

java_home="$(find_jdk17)"
if [ -n "$java_home" ]; then
    echo "Already installed: $java_home"
else
    if [ "$os" = "mac" ]; then install_mac_jdk; else install_linux_jdk; fi
    java_home="$(find_jdk17)"
    [ -n "$java_home" ] || fail "The new JDK 17 does not run here. Systems such as Alpine and NixOS cannot run it: install JDK 17 with your package manager, set JAVA_HOME, then run this again."
fi
if [ -n "${JAVA_HOME:-}" ] && [ "$JAVA_HOME" != "$java_home" ]; then
    echo "Changing your JAVA_HOME. The old value was: $JAVA_HOME"
fi
export JAVA_HOME="$java_home"

printf '\n[2/4] Android command-line tools\n'
export ANDROID_HOME="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$default_sdk}}"
if ! can_write "$ANDROID_HOME"; then
    echo "Cannot write to $ANDROID_HOME, so the SDK goes to $default_sdk"
    ANDROID_HOME="$default_sdk"
    can_write "$ANDROID_HOME" || fail "Cannot write to $ANDROID_HOME either."
fi
tools_dir="$ANDROID_HOME/cmdline-tools/latest"
if tools_work "$tools_dir"; then
    echo "Already installed: $tools_dir"
else
    curl -fL --retry 3 --progress-bar -o "$stage/tools.zip" "$tools_url"
    unzip -q "$stage/tools.zip" -d "$stage"
    mkdir -p "$ANDROID_HOME/cmdline-tools"
    # mv into an existing folder nests instead of replacing.
    rm -rf "$tools_dir"
    mv "$stage/cmdline-tools" "$tools_dir"
    tools_work "$tools_dir" || fail "The new Android tools in $tools_dir do not run."
fi

rc_changed=0
set_in_rc JAVA_HOME "$JAVA_HOME"
set_in_rc ANDROID_HOME "$ANDROID_HOME"
# Android builds stop when this older variable names a different SDK.
if [ -n "${ANDROID_SDK_ROOT:-}" ] && [ "$ANDROID_SDK_ROOT" != "$ANDROID_HOME" ]; then
    echo "Changing your ANDROID_SDK_ROOT. The old value was: $ANDROID_SDK_ROOT"
    set_in_rc ANDROID_SDK_ROOT "$ANDROID_HOME"
    export ANDROID_SDK_ROOT="$ANDROID_HOME"
fi
path_line='export PATH="$JAVA_HOME/bin:$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$PATH"'
# This line uses the variables above, so it must come after them.
if [ "$rc_changed" = 1 ] || ! grep -qxF "$path_line" "$rc"; then append_to_rc "$path_line"; fi
export PATH="$JAVA_HOME/bin:$tools_dir/bin:$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$PATH"

printf '\n[3/4] Android SDK packages\n'
# `yes` always dies of a closed pipe, which pipefail would report as a failure.
{ yes 2>/dev/null || true; } | sdkmanager --licenses >/dev/null
install_packages "platforms;android-37.0" "build-tools;37.0.0" "platform-tools" "emulator" "$system_image"

# sdkmanager skips a damaged package that it already recorded, so remove it first.
if ! adb_works; then
    echo "Repairing adb..."
    rm -rf "$ANDROID_HOME/platform-tools"
    install_packages "platform-tools"
fi
if ! emulator_works; then
    echo "Repairing the emulator..."
    rm -rf "$ANDROID_HOME/emulator"
    install_packages "emulator"
fi

# avdmanager lists only working devices. A broken one keeps its name, so try the next name and leave its data alone.
avds="$(avdmanager list avd -c)"
avd="$(grep -xE 'my_avd(_[23])?' <<< "$avds" | head -n 1 || true)"
if [ -n "$avd" ]; then
    echo "Emulator $avd already exists"
else
    for name in my_avd my_avd_2 my_avd_3; do
        if avdmanager create avd -n "$name" -k "$system_image" -d pixel_4; then avd="$name"; break; fi
    done
    [ -n "$avd" ] || fail "Emulator creation failed."
fi

printf '\n[4/4] Checking the setup\n'
is_jdk17 "$JAVA_HOME" || fail "JDK check failed."
adb_works || fail "adb check failed."
if ! emulator_works; then
    [ "$os" = "linux" ] || fail "Emulator check failed."
    # Phones still work, so missing desktop libraries should not fail the whole setup.
    echo "Warning: the emulator does not run, usually because of missing system libraries. A connected phone works without it. The reason:"
    "$ANDROID_HOME/emulator/emulator" -version 2>&1 | tail -n 5 || true
fi

# The CLI reads this to create an app without a new terminal.
if [ -n "${RN_AUTO_ENV:-}" ]; then printf '%s\n%s\n' "$JAVA_HOME" "$ANDROID_HOME" > "$RN_AUTO_ENV"; fi

printf '\nSetup complete. Variables were added to %s. Open a new terminal to use them.\n' "$rc"
case "$shell_name" in
    zsh | bash | sh | dash | ksh) ;;
    *) echo "Your shell is $shell_name, which may not read that file. Set JAVA_HOME and ANDROID_HOME there yourself." ;;
esac
