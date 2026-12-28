#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")"
(( EUID != 0 )) || { echo "Run without sudo"; exit 1; }
conf=/etc/greetd/config.toml
backup=/etc/greetd/config.toml.before-redarch
share=/usr/local/share/redarch-greeter
lib=/usr/local/lib/redarch-greeter

case "${1:-}" in
    restore)
        sudo test -f "$backup"
        sudo cp -a -- "$backup" "$conf"
        echo "Previous greetd configuration restored. Reboot when ready."
        exit 0 ;;
    deps)
        sudo pacman -Syu --needed base-devel qt6-base qt6-declarative qt6-wayland \
            greetd greetd-tuigreet sway swayidle inter-font
        exit 0 ;;
    install) ;;
    *) echo "Usage: bash setup.sh deps|install|restore"; exit 2 ;;
esac
for cmd in sway swaymsg swayidle tuigreet greetd start-hyprland; do
    test -x "/usr/bin/$cmd" || { echo "Missing /usr/bin/$cmd"; exit 1; }
done
id greeter >/dev/null
test -s ../../.config/hypr/wallpaper.png
make clean
make
# make check-memory check-ui check
sudo install -Dm755 build/redarch-greeter "$lib/redarch-greeter"
sudo install -m755 launch session "$lib/"
sudo install -Dm644 sway.conf "$share/sway.conf"
sudo install -m644 ../../.config/hypr/wallpaper.png "$share/wallpaper.png"
if ! sudo test -e "$backup"; then
    sudo cp -a -- "$conf" "$backup"
fi
sudo install -m644 config.toml "$conf.new"
sudo mv -fT "$conf.new" "$conf"
echo "Installed. No services restarted. Use F2 for tuigreet."
