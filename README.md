# RedArch
Quickstart:
```bash
curl -fLO https://raw.githubusercontent.com/Skldn-ops/redarch/main/install.sh
```
# Greeter

```bash
bash setup.sh deps
bash setup.sh install
sudo systemctl enable greetd.service
```

## Recover from different TTY

```bash
sudo cp -a /etc/greetd/config.toml.before-redarch /etc/greetd/config.toml
sudo reboot
```
## Diagnostics
```bash
sudo journalctl -b -u greetd.service.
```
