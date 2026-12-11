local mod = get_mod("Sisters of the Discotheque")

local ipairs = ipairs
local pcall = pcall
local type = type
local tonumber = tonumber
local tostring = tostring
local math_random = math.random
local table_remove = table.remove

local AUDIO_MIN = 5
local AUDIO_MAX = 90
local AUDIO_DECAY = 0

local function log(fmt, ...)
	if mod._settings.debug then
		mod:info(fmt, ...)
	end
end

local Jukebox = class("SistersDiscothequeJukebox")

Jukebox.init = function(self, simple_audio, tracks)
	self.simple_audio = simple_audio
	self.tracks = simple_audio and tracks or {}
	self.bag = {}
	self.durations = {}
end

Jukebox.draw = function(self, avoid_path)
	local tracks = self.tracks

	if #tracks == 0 then
		return nil
	end

	local bag = self.bag

	if #bag == 0 then
		for i = 1, #tracks do
			bag[i] = tracks[i]
		end
	end

	local index = math_random(1, #bag)

	if #bag > 1 and avoid_path and bag[index].path == avoid_path then
		index = index % #bag + 1
	end

	return table_remove(bag, index)
end

Jukebox.duration_of = function(self, path)
	local sa = self.simple_audio

	if not (sa and sa.file_info) then
		return nil
	end

	local cached = self.durations[path]

	if cached == nil then
		local ok, info = pcall(sa.file_info, path)
		local seconds = ok and type(info) == "table" and tonumber(info.duration)

		cached = seconds and seconds > 0 and seconds or false
		self.durations[path] = cached
	end

	return cached or nil
end

Jukebox.warm = function(self)
	local sa = self.simple_audio

	if not sa then
		return
	end

	for _, track in ipairs(self.tracks) do
		local ok, id = pcall(sa.play_file, track.path, { audio_type = "sfx", volume = 0, loop = false })

		if ok and id then
			pcall(sa.stop_file, id)
		end
	end
end

-- ─────────────────────────────────────────────────────────────────────

Jukebox.play = function(self, path, volume, start, position, filters)
	local sa = self.simple_audio

	if not sa or not path then
		return nil
	end

	local settings = { audio_type = "sfx", volume = volume or 100, loop = true }

	if filters then
		settings.filters = filters
	end

	if start and start > 0 then
		settings.pos = start
	end

	local ok, id = pcall(sa.play_file, path, settings, position, AUDIO_DECAY, AUDIO_MIN, AUDIO_MAX)

	if ok and id then
		return id
	end

	log("jukebox: play_file '%s' failed", tostring(path))

	return nil
end

Jukebox.set_position = function(self, id, source_pos)
	local sa = self.simple_audio

	if sa and id then
		pcall(sa.set_position, id, source_pos, AUDIO_DECAY, AUDIO_MIN, AUDIO_MAX)
	end
end

Jukebox.stop = function(self, id)
	local sa = self.simple_audio

	if sa and id then
		pcall(sa.stop_file, id)
	end
end

Jukebox.play_sample = function(self, path, volume, on_finished)
	local sa = self.simple_audio

	if not sa or not path then
		return nil
	end

	local ok, id = pcall(sa.play_file, path, { audio_type = "sfx", volume = volume, loop = false, on_finished = on_finished })

	return ok and id or nil
end

return Jukebox
