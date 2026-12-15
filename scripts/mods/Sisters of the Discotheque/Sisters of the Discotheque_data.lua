local mod = get_mod("Sisters of the Discotheque")

local TrackOptions = mod:io_dofile("Sisters of the Discotheque/scripts/mods/Sisters of the Discotheque/modules/TrackOptions")

mod.track_options = TrackOptions

local tracks, pool_tracks = TrackOptions.list_tracks()

TrackOptions.tracks = tracks
TrackOptions.pool_tracks = pool_tracks

local all_tracks = TrackOptions.all_tracks()

local function numeric(setting_id, default_value, min, max, decimals)
	return {
		setting_id = setting_id,
		type = "numeric",
		default_value = default_value,
		range = { min, max },
		decimals_number = decimals or 0,
	}
end

local widgets = {
	{
		setting_id = "sd_audio_enabled",
		type = "checkbox",
		default_value = true,
	},
	numeric("sd_master_volume", 100, 0, 400),
	{
		setting_id = "sd_one_song",
		type = "checkbox",
		default_value = false,
	},
	{
		setting_id = "sd_mute_sermon",
		type = "checkbox",
		default_value = false,
	},
	numeric("sd_bpm", TrackOptions.DEFAULT_BPM, TrackOptions.MIN_BPM, TrackOptions.MAX_BPM),
	numeric("sd_intensity", 5, 1, 200),
	numeric("sd_idle_intensity", 1, 0, 100),
	numeric("sd_burst", 2, 2, 30),
	numeric("sd_cone_angle", 50, 10, 160),
	numeric("sd_range", 12.5, 5, 60, 1),
	numeric("sd_lights", 5, 1, 9),
	{
		setting_id = "sd_broadcaster",
		type = "checkbox",
		default_value = true,
	},
	{
		setting_id = "sd_icon",
		type = "checkbox",
		default_value = true,
	},
	numeric("sd_icon_intensity", 10, 1, 200),
}

if get_mod("Astropath") then
	widgets[#widgets + 1] = {
		setting_id = "sd_share_hear_others",
		type = "checkbox",
		default_value = true,
	}
	widgets[#widgets + 1] = numeric("sd_share_max_download_mb", TrackOptions.DEFAULT_DOWNLOAD_MB, TrackOptions.MIN_DOWNLOAD_MB, TrackOptions.MAX_DOWNLOAD_MB)
	widgets[#widgets + 1] = {
		setting_id = "sd_share_announce",
		type = "checkbox",
		default_value = true,
	}
end

if #all_tracks > 0 then
	widgets[#widgets + 1] = TrackOptions.build_widgets(all_tracks)
	widgets[#widgets + 1] = {
		setting_id = "sd_preview_track",
		type = "button",
		title = "sd_preview_track",
		button_text = "sd_preview_track_button",
		button_trigger = "pressed",
		function_name = "preview_selected_track",
	}
else
	widgets[#widgets + 1] = {
		setting_id = "sd_no_tracks",
		type = "button",
		title = "sd_no_tracks",
		button_text = "sd_no_tracks_button",
		button_trigger = "pressed",
		function_name = "report_no_tracks",
	}
end

widgets[#widgets + 1] = {
	setting_id = "sd_debug",
	type = "checkbox",
	default_value = false,
}

return {
	name = mod:localize("mod_name"),
	description = mod:localize("mod_description"),
	is_togglable = true,
	allow_rehooking = true,
	options = {
		widgets = widgets,
	},
}
