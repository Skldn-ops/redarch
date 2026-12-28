hl.on("hyprland.start", function()
	hl.exec_cmd("waybar")
	hl.exec_cmd("swaync")
	hl.exec_cmd("udiskie")
	hl.exec_cmd("hypridle")
	hl.exec_cmd("systemctl --user start hyprolkitagent")
	hl.exec_cmd("sh ~/.config/hypr/scripts/wallpaper.sh")
	hl.exec_cmd("wl-clip-persist --clipboard regular")

	hl.exec_cmd([[
        swayidle -w \
            timeout 120 "hyprctl dispatch 'hl.dsp.dpms({action = \"disable\"})'" \
            resume "hyprctl dispatch 'hl.dsp.dpms({action = \"enable\"})'"
    ]])
end)
