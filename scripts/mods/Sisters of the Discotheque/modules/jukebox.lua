local mod = get_mod("Sisters of the Discotheque")

local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local type = type
local tonumber = tonumber
local tostring = tostring
local math_random = math.random
local table_remove = table.remove

local AUDIO_MIN = 5
local AUDIO_MAX = 90
local AUDIO_DECAY = 0
local ANY = "any"

local function log(fmt, ...)
	if mod._settings.debug then
		mod:info(fmt, ...)
	end
end

local Jukebox = class("SistersDiscothequeJukebox")

Jukebox.ANY = ANY

Jukebox.init = function(self, simple_audio, tracks, pool_tracks)
	self.simple_audio = simple_audio
	self.tracks = simple_audio and tracks or {}
	self.pool_tracks = {}

	if simple_audio and pool_tracks then
		for pool, own in pairs(pool_tracks) do
			local list = {}

			if #own > 0 then
				for i = 1, #own do
					list[#list + 1] = own[i]
				end

				for i = 1, #self.tracks do
					list[#list + 1] = self.tracks[i]
				end
			end

			self.pool_tracks[pool] = list
		end
	end
	self.bag = {}
	self.pool_bags = {}
	self.any_tracks = {}

	if simple_audio and pool_tracks and #self.tracks == 0 then
		for _, own in pairs(pool_tracks) do
			for i = 1, #own do
				self.any_tracks[#self.any_tracks + 1] = own[i]
			end
		end
	end

	self.pool_tracks[ANY] = self.any_tracks
	self.durations = {}
end

Jukebox.has_pool = function(self, pool)
	local tracks = self.pool_tracks[pool]

	return tracks ~= nil and #tracks > 0
end

Jukebox.draw = function(self, avoid_path, pool)
	local tracks = self.tracks
	local bag = self.bag

	if pool and self:has_pool(pool) then
		tracks = self.pool_tracks[pool]
		bag = self.pool_bags[pool]

		if not bag then
			bag = {}
			self.pool_bags[pool] = bag
		end
	end

	if #tracks == 0 then
		return nil
	end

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

	local function warm_list(list, warmed)
		for _, track in ipairs(list) do
			if not warmed[track.path] then
				warmed[track.path] = true

				local ok, id = pcall(sa.play_file, track.path, { audio_type = "sfx", volume = 0, loop = false })

				if ok and id then
					pcall(sa.stop_file, id)
				end
			end
		end
	end

	local warmed = {}

	warm_list(self.tracks, warmed)

	for _, list in pairs(self.pool_tracks) do
		warm_list(list, warmed)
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
