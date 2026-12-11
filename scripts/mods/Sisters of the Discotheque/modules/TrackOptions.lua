local mod = get_mod("Sisters of the Discotheque")

local SCRIPT_PATH = "Sisters of the Discotheque/scripts/mods/Sisters of the Discotheque/"
local MOD_DIR = "mods/Sisters of the Discotheque/"

local BPM = mod:io_dofile(SCRIPT_PATH .. "modules/bpm")
local FileStat = mod:io_dofile(SCRIPT_PATH .. "modules/disco_share/file_stat")

BPM.open_read = FileStat and FileStat.open_read

local M = {}

local EXTENSIONS = {
	"opus", "mp3", "ogg", "oga", "wav", "flac", "m4a", "aac",
	"mp4", "webm", "mkv", "mov", "flv",
}
local AUDIO_DIR = MOD_DIR .. "audio/"

local DEFAULT_VOLUME = 80
local DEFAULT_BPM = 90
local SUFFIX_VOLUME = "_volume"
local SUFFIX_BPM = "_bpm"

M.EXTENSIONS = EXTENSIONS
M.SCRIPT_PATH = SCRIPT_PATH
M.MOD_DIR = MOD_DIR
M.SONG_PREFIX = "sd_song_"
M.DEFAULT_VOLUME = DEFAULT_VOLUME
M.DEFAULT_BPM = DEFAULT_BPM
M.MIN_BPM = BPM.MIN_BPM
M.MAX_BPM = BPM.MAX_BPM
M.MIN_DOWNLOAD_MB = 1
M.MAX_DOWNLOAD_MB = 8
M.DEFAULT_DOWNLOAD_MB = 8
M.tracks = {}

M.basename = function(path)
	return string.match(path, "[^/\\]+$") or path
end

local function checksum(text)
	local h = 5381

	for i = 1, #text do
		h = (h * 33 + string.byte(text, i)) % 4294967296
	end

	return h % 100000
end

local function safe_id(name)
	local s = string.lower(name)

	s = string.gsub(s, "%.%w+$", "")
	s = string.gsub(s, "[^%w]+", "_")
	s = string.gsub(s, "^_+", "")
	s = string.gsub(s, "_+$", "")
	s = string.sub(s, 1, 40)

	if s == "" then
		s = "track"
	end

	return s
end

M.id_for = function(name)
	return M.SONG_PREFIX .. safe_id(name) .. "_" .. tostring(checksum(name))
end

local function scan_failed(reason)
	reason = string.gsub(tostring(reason), "%%", "")
	M.scan_error = reason
	mod:info("%s", "No tracks loaded: " .. reason)
end

M.list_tracks = function()
	local sa = get_mod("SimpleAudio")
	local tracks, seen = {}, {}
	local scan_error

	M.scan_error = nil

	if not sa then
		scan_failed("SimpleAudio is not loaded. Check it is installed, enabled, and listed above Sisters of the Discotheque in mod_load_order.txt")

		return tracks
	end

	if type(sa.glob) ~= "function" then
		scan_failed("SimpleAudio has no glob function. Update SimpleAudio")

		return tracks
	end

	for _, ext in ipairs(EXTENSIONS) do
		local ok, result = pcall(sa.glob, AUDIO_DIR .. "*." .. ext)

		if ok and result then
			local ok_list, list = pcall(result.list, result)

			if ok_list and type(list) == "table" then
				for i = 1, #list do
					local path = tostring(list[i])
					local name = M.basename(path)

					if not seen[name] then
						seen[name] = true
						tracks[#tracks + 1] = {
							name = name,
							id = M.id_for(name),
							path = path,
							detected_bpm = BPM.detect(path, name),
						}
					end
				end
			elseif not scan_error then
				scan_error = tostring(list)
			end
		elseif not ok and not scan_error and not string.find(tostring(result), "No audio files matched", 1, true) then
			scan_error = tostring(result)
		end
	end

	if #tracks == 0 then
		if scan_error then
			scan_failed("SimpleAudio could not scan " .. AUDIO_DIR .. ": " .. scan_error)
		else
			scan_failed("No audio files found in " .. AUDIO_DIR)
		end
	end

	table.sort(tracks, function(a, b) return a.name < b.name end)

	return tracks
end

-- ─────────────────────────────────────────────────────────────────────

M.bpm_for = function(track)
	return tonumber(mod:get(track.id .. SUFFIX_BPM)) or track.detected_bpm or DEFAULT_BPM
end

M.volume_for = function(track)
	return tonumber(mod:get(track.id .. SUFFIX_VOLUME)) or DEFAULT_VOLUME
end

M.build_widgets = function(tracks)
	local blocks, options = {}, { localize = false }

	options[1] = { text = mod:localize("sd_select_song"), value = "none", show_widgets = {} }

	for i = 1, #tracks do
		local track = tracks[i]
		local id = track.id

		blocks[i] = {
			setting_id = id,
			type = "group",
			title = track.name,
			localize = false,
			sub_widgets = {
				{
					setting_id = id .. SUFFIX_VOLUME,
					type = "numeric",
					title = "sd_song_volume",
					localize = true,
					default_value = DEFAULT_VOLUME,
					range = { 1, 100 },
					decimals_number = 0,
				},
				{
					setting_id = id .. SUFFIX_BPM,
					type = "numeric",
					title = "sd_song_bpm",
					tooltip = "sd_song_bpm_description",
					localize = true,
					default_value = track.detected_bpm or DEFAULT_BPM,
					range = { M.MIN_BPM, M.MAX_BPM },
					decimals_number = 0,
				},
			},
		}

		options[i + 1] = { text = track.name, value = id, show_widgets = { i } }
	end

	local stored = mod:get("sd_track_selector")

	if stored ~= nil then
		local known = false

		for i = 1, #options do
			if options[i].value == stored then
				known = true

				break
			end
		end

		if not known then
			mod:set("sd_track_selector", "none")
		end
	end

	return {
		setting_id = "sd_track_selector",
		type = "dropdown",
		title = "sd_song_settings",
		default_value = "none",
		options = options,
		sub_widgets = blocks,
	}
end

M.selected_track = function()
	local id = mod:get("sd_track_selector")

	if not id or id == "none" then
		return nil
	end

	for _, track in ipairs(M.tracks) do
		if track.id == id then
			return track
		end
	end

	return nil
end

return M
