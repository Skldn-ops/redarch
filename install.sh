#!/usr/bin/env bash
set -Eeuo pipefail

DOTFILES_REPO="https://github.com/Skldn-ops/redarch.git"
DOTFILES_SUBDIR="."

DOTFILES_PATHS=(.config .local .fonts .themes .icons .bashrc .bash_profile .profile .zshrc .zprofile .gitconfig .vimrc .gtkrc-2.0 .Xresources)

DISABLE_FAILLOCK=true
ENABLE_DOCKER=true
ENABLE_FSTRIM=true

TARGET_USER=$(id -un)
BACKUP_DIR="$HOME/.arch-setup-backups/$(date +%Y%m%d-%H%M%S)-$$"
WORK_DIR=$(mktemp -d)
trap 'printf "\nError on line %s. Copies: %s\n" "$LINENO" "$BACKUP_DIR" >&2' ERR
trap '[[ -z "$WORK_DIR" ]] || rm -rf -- "$WORK_DIR"' EXIT
step() { printf '\n=== %s ===\n' "$*"; }
fail() { printf '%s\n' "$*" >&2; exit 1; }

[[ $EUID -ne 0 ]] || fail 'Execute ./install.sh without sudo.'
[[ -n "$DOTFILES_REPO" ]] || fail 'DOTFILES_REPO NOT DEFINED'
[[ -f /etc/arch-release ]] || fail 'Only for Arch Linux.'
[[ -t 0 ]] || fail 'Launch script in interactive mode'

step 'Select device type'
while true; do
    printf '  0) Desktop\n  1) Laptop\n'
    read -rp 'Select device type [0/1]: ' device || fail 'No device type selected.'
    case "$device" in
        0) IS_LAPTOP=false; break ;;
        1) IS_LAPTOP=true; break ;;
        *) printf 'Incorrect selection. Please enter 0 or 1.\n' ;;
    esac
done

step 'Configure power management'
while true; do
    printf '  0) Without TLP\n  1) With TLP\n'
    read -rp 'Select power management [0/1]: ' power || fail 'No power management option selected.'
    case "$power" in
        0) INSTALL_TLP=false; WAYBAR_VARIANT=no-tlp; break ;;
        1) INSTALL_TLP=true; WAYBAR_VARIANT=tlp; break ;;
        *) printf 'Incorrect selection. Please enter 0 or 1.\n' ;;
    esac
done

step 'Select AUR packages'
while true; do
    printf '  0) No\n  1) Yes\n'
    read -rp 'Install AUR packages [0/1]: ' aur || fail 'No AUR option selected.'
    case "$aur" in
        0) INSTALL_AUR=false; break ;;
        1) INSTALL_AUR=true; break ;;
        *) printf 'Incorrect selection. Please enter 0 or 1.\n' ;;
    esac
done

step 'Login screen'
while true; do
    printf '  0) tuigreet (default)\n  1) RedArch Qt greeter (Sway + Qt6)\n'
    read -rp 'Login screen [0/1]: ' greeter_mode || fail 'No login screen selected.'
    case "${greeter_mode:-0}" in
        0) graphical=false; break ;;
        1) graphical=true; break ;;
    esac
done

step 'Install Git'
sudo pacman -Syu --needed --noconfirm git

step 'Download repository'
git clone -- "$DOTFILES_REPO" "$WORK_DIR/dotfiles"

BASE_DIR="$WORK_DIR/dotfiles"
DOT_ROOT="$BASE_DIR/$DOTFILES_SUBDIR"

for file in packages.txt greetd/config.toml; do
    [[ -f "$BASE_DIR/$file" ]] || fail "No file $file"
done

if [[ "$INSTALL_AUR" == true ]]; then
    [[ -f "$BASE_DIR/aur-packages.txt" ]] || fail 'No file aur-packages.txt'
fi

[[ -d "$DOT_ROOT/.config" ]] || fail 'No .config directory'

WAYBAR_SOURCE="$DOT_ROOT/.config/waybar"
for file in colours.css "config-${WAYBAR_VARIANT}.jsonc" "style-${WAYBAR_VARIANT}.css"; do
    [[ -f "$WAYBAR_SOURCE/$file" ]] || fail "No Waybar file: $file"
done
if [[ "$INSTALL_TLP" == true ]]; then
    for file in power-packages.txt tlp/10-redarch-power.conf; do
        [[ -f "$BASE_DIR/$file" ]] || fail "No file $file"
    done
fi

cp -- "$WAYBAR_SOURCE/config-${WAYBAR_VARIANT}.jsonc" "$WAYBAR_SOURCE/config.jsonc"
cp -- "$WAYBAR_SOURCE/style-${WAYBAR_VARIANT}.css" "$WAYBAR_SOURCE/style.css"

sudo -v
mkdir -p -m 700 "$BACKUP_DIR" "$BACKUP_DIR/home" "$BACKUP_DIR/system"

backup_system() {
    local file=$1
    if sudo test -e "$file" || sudo test -L "$file"; then
        sudo mkdir -p "$BACKUP_DIR/system$(dirname "$file")"
        sudo cp -a -- "$file" "$BACKUP_DIR/system$file"
    fi
}
write_system() {
    local file=$1
    backup_system "$file"
    sudo install -d -m 755 "$(dirname "$file")"
    sudo tee "$file" >/dev/null
}

step 'Install official packages and fonts'
mapfile -t packages < <(awk 'NF && $1 !~ /^#/ {print $1}' "$BASE_DIR/packages.txt")
if [[ "$INSTALL_TLP" == true ]]; then
    mapfile -t power_packages < <(awk 'NF && $1 !~ /^#/ {print $1}' "$BASE_DIR/power-packages.txt")
    packages+=("${power_packages[@]}")
fi
# rsync is an additional dependency for backup-aware dotfile deployment.
sudo pacman -Syu --needed --noconfirm "${packages[@]}" rsync

step 'Install yay'
if ! command -v yay >/dev/null; then
    git clone https://aur.archlinux.org/yay.git "$WORK_DIR/yay"
    (cd "$WORK_DIR/yay" && makepkg -si --noconfirm)
fi

if [[ "$INSTALL_AUR" == true ]]; then
    step 'Install AUR packages'
    mapfile -t aur_packages < <(awk 'NF && $1 !~ /^#/ && $1 != "yay" {print $1}' "$BASE_DIR/aur-packages.txt")
    if ((${#aur_packages[@]})); then
        # Interactive by design: inspect PKGBUILDs and approve AUR builds.
        yay -S --needed "${aur_packages[@]}"
    fi
fi

if [[ "$INSTALL_TLP" == true ]]; then
    step 'Configure TLP and power profiles'
    backup_system /etc/tlp.d/10-redarch-power.conf
    
    sudo install -Dm644 "$BASE_DIR/tlp/10-redarch-power.conf" /etc/tlp.d/10-redarch-power.conf
    
    if pacman -Q power-profiles-daemon >/dev/null 2>&1; then
        sudo systemctl mask --now power-profiles-daemon.service
    fi
    
    sudo systemctl enable tlp.service
    sudo systemctl restart tlp.service
    sudo systemctl enable --now tlp-pd.service
else
    if pacman -Q tlp >/dev/null 2>&1 || pacman -Q tlp-pd >/dev/null 2>&1; then
        printf 'Warning: existing TLP packages are not removed when TLP installation is skipped.\n' >&2
    fi
fi

step 'Rsync dotfiles to .config'
for path in "${DOTFILES_PATHS[@]}"; do
    [[ -e "$DOT_ROOT/$path" || -L "$DOT_ROOT/$path" ]] || continue
    mkdir -p "$HOME/$(dirname "$path")" "$BACKUP_DIR/home/$(dirname "$path")"
    # Copy directories into their parent; keep unrelated existing files.
    rsync -a --backup --backup-dir="$BACKUP_DIR/home/$(dirname "$path")" -- \
        "$DOT_ROOT/$path" "$HOME/$(dirname "$path")/"
done
if [[ -f "$HOME/.config/qt6ct/qt6ct.conf" ]]; then
    sed -i "s|^color_scheme_path=.*|color_scheme_path=$HOME/.config/qt6ct/colors/redarch.conf|" \
        "$HOME/.config/qt6ct/qt6ct.conf"
fi
# Restore executable bits through git/rsync; repair known session script if needed.
if [[ -f "$HOME/.config/hypr/scripts/session-menu.sh" ]]; then
    chmod +x "$HOME/.config/hypr/scripts/session-menu.sh"
fi


step 'Faillock configure'
if [[ "$DISABLE_FAILLOCK" == true ]]; then
    backup_system /etc/security/faillock.conf
    sudo sed -i -E '/^[[:space:]]*#?[[:space:]]*deny[[:space:]]*=/d' /etc/security/faillock.conf
    printf '\ndeny=0\n' | sudo tee -a /etc/security/faillock.conf >/dev/null
fi

if [[ "$IS_LAPTOP" == true ]]; then
    step 'HandleLidSwitch=ignore'
    write_system /etc/systemd/logind.conf.d/99-arch-setup-lid.conf <<'LID'
[Login]
HandleLidSwitch=ignore
HandleLidSwitchExternalPower=ignore
HandleLidSwitchDocked=ignore
LID

    # Do not restart logind in an active graphical session. Reboot later.
fi

step 'Disable PC speaker'
printf 'blacklist pcspkr\n' | write_system /etc/modprobe.d/nobeep.conf
if [[ -d /sys/module/pcspkr ]]; then
    sudo modprobe -r pcspkr || printf 'pcspkr disabled.\n' >&2
fi

step 'NetworkManager + systemd-resolved'
# Do not silently disable a different network backend.
for unit in systemd-networkd.service dhcpcd.service iwd.service; do
    if systemctl is-active --quiet "$unit"; then
        printf 'Warning: active %s\n' "$unit" >&2
    fi
done
printf '[main]\ndns=systemd-resolved\n' | write_system /etc/NetworkManager/conf.d/dns.conf
sudo systemctl enable --now systemd-resolved.service
sudo systemctl enable --now NetworkManager.service
if [[ $(readlink /etc/resolv.conf || true) != /run/systemd/resolve/stub-resolv.conf ]]; then
    backup_system /etc/resolv.conf
    if ! sudo test -e /etc/resolv.conf.backup && ! sudo test -L /etc/resolv.conf.backup; then
        if sudo test -e /etc/resolv.conf || sudo test -L /etc/resolv.conf; then
            sudo cp -a /etc/resolv.conf /etc/resolv.conf.backup
        fi
    fi
    sudo ln -sfn /run/systemd/resolve/stub-resolv.conf /etc/resolv.conf
fi
if command -v openvpn3-admin >/dev/null 2>&1; then
    step 'Configure OpenVPN 3'
    sudo openvpn3-admin netcfg-service --config-set systemd-resolved true
fi


step 'greetd'
backup_system /etc/greetd/config.toml
if [[ "$graphical" == true ]]; then
    bash "$BASE_DIR/greetd/redarch-greeter/setup.sh" deps
    bash "$BASE_DIR/greetd/redarch-greeter/setup.sh" install
else
    sudo install -Dm644 "$BASE_DIR/greetd/config.toml" /etc/greetd/config.toml
fi
# Do not start it now or forcibly replace an existing display manager.
sudo systemctl enable greetd.service

# if [[ -f "$BASE_DIR/vconsole.conf" ]]; then
#     step 'TTY font and keyboard'
#     backup_system /etc/vconsole.conf
#     sudo install -Dm644 "$BASE_DIR/vconsole.conf" /etc/vconsole.conf
# fi

step 'Docker и TRIM'
if [[ "$ENABLE_DOCKER" == true ]]; then
    sudo usermod -aG docker "$TARGET_USER"
    sudo systemctl disable docker.service docker.socket containerd
fi
if [[ "$ENABLE_FSTRIM" == true ]]; then
    sudo systemctl enable --now fstrim.timer
fi

step 'Fonts cache'
fc-cache -f
printf '\nDone. Backups: %s\n' "$BACKUP_DIR"
