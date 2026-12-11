return {
	run = function()
		fassert(rawget(_G, "new_mod"), "`Sisters of the Discotheque` encountered an error loading the Darktide Mod Framework.")

		new_mod("Sisters of the Discotheque", {
			mod_script       = "Sisters of the Discotheque/scripts/mods/Sisters of the Discotheque/Sisters of the Discotheque",
			mod_data         = "Sisters of the Discotheque/scripts/mods/Sisters of the Discotheque/Sisters of the Discotheque_data",
			mod_localization = "Sisters of the Discotheque/scripts/mods/Sisters of the Discotheque/Sisters of the Discotheque_localization",
		})
	end,
	packages = {},
	load_after = {
		"SimpleAudio",
		"Astropath",
	},
}
