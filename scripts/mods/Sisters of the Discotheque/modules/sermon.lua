local mod = get_mod("Sisters of the Discotheque")

local TrackOptions = mod.track_options

local Managers = Managers
local Unit = Unit
local Vector3 = Vector3
local Quaternion = Quaternion
local pairs = pairs
local next = next
local tostring = tostring
local string_gsub = string.gsub
local math_rad = math.rad
local math_floor = math.floor
local math_clamp = math.clamp
local math_huge = math.huge
local unit_alive = Unit.alive
local unit_world_position = Unit.world_position
local unit_world_rotation = Unit.world_rotation
local unit_has_node = Unit.has_node
local unit_node = Unit.node
local quaternion_flat_no_roll = Quaternion.flat_no_roll
local vector3_up = Vector3.up
local vector3_length = Vector3.length
local vector3_normalize = Vector3.normalize
local vector3_dot = Vector3.dot
local quaternion_forward = Quaternion.forward

local PALETTE = {
	{ 1, 0.78, 0.2 },
	{ 1, 1, 1 },
	{ 0.85, 0.05, 0.1 },
	{ 0.55, 0.15, 0.9 },
	{ 0.1, 0.35, 1 },
}

local IDLE_COLOUR = PALETTE[1]

local LOCAL_KEY = "local"
local DEFAULT_VOLUME = TrackOptions.DEFAULT_VOLUME
local DEFAULT_BPM = TrackOptions.DEFAULT_BPM
local FETCH_POLL = 1
local LIGHT_RETRY = 1
local MAX_SPEAKERS = 12

local SOURCE_HEIGHT = 1
local ICON_HEIGHT = 2
local SOURCE_NODE = "speaker"
local ICON_NODE = "fx_head"
local BALL_BEAMS = 8
local BLAST_SWEEP_SPEED = 1.6
local IDLE_SWEEP_SPEED = 0.4

local FACING_PENALTY = 15
local LOWPASS = "lowpass=f=500"

local function log(fmt, ...)
	if mod._settings.debug then
		mod:info(fmt, ...)
	end
end

local function local_camera_position()
	local player = Managers.player and Managers.player:local_player_safe(1)
	local cam = Managers.state and Managers.state.camera
	local vp = player and player.viewport_name

	if not (player and cam and vp and cam:has_viewport(vp) and cam:has_camera(vp)) then
		return nil
	end

	return cam:camera_position(vp)
end

local function source_pose(speaker)
	local host = speaker.host_unit
	local height = speaker.ball and ICON_HEIGHT or SOURCE_HEIGHT

	if host then
		if not unit_alive(host) then
			return nil
		end

		local rotation = unit_world_rotation(host, 1)
		local forward = quaternion_forward(quaternion_flat_no_roll and quaternion_flat_no_roll(rotation) or rotation)
		local node_name = speaker.ball and ICON_NODE or SOURCE_NODE

		if unit_has_node and unit_has_node(host, node_name) then
			return unit_world_position(host, unit_node(host, node_name)), forward
		end

		return unit_world_position(host, 1) + vector3_up() * height, forward
	end

	return Vector3(speaker.px, speaker.py, speaker.pz + height), Vector3(speaker.fx, speaker.fy, speaker.fz)
end

local function view_of(pos, listener)
	if not listener then
		return nil, 0
	end

	local offset = listener - pos
	local dist = vector3_length(offset)

	if dist <= 0.001 then
		return nil, 0
	end

	return vector3_normalize(offset), dist
end

local function draw_track(avoid_path)
	local jukebox = mod.jukebox

	return mod._settings.audio_enabled and jukebox and jukebox:draw(avoid_path) or nil
end

local function report(text)
	mod:info("%s", (string_gsub(text, "%%", "")))
end

-- ─────────────────────────────────────────────────────────────────────

local Sermon = class("SistersDiscothequeSermon")

Sermon.init = function(self, lights_class)
	self.Lights = lights_class
	self.speakers = {}
	self.sets = {}
	self.holds = {}
	self.planted_counter = 0
	self.clock = 0
	self.count = 0
end

Sermon.set_for = function(self, key, is_local, account_id, solo)
	local set = self.sets[key]

	if not set then
		set = {
			key = key,
			is_local = is_local or false,
			account_id = account_id,
			solo = solo or false,
			bpm = mod._settings.bpm,
			volume = DEFAULT_VOLUME,
			playhead = 0,
		}
		self.sets[key] = set
	end

	return set
end

Sermon.set_blasting = function(self, set)
	for _, speaker in pairs(self.speakers) do
		if speaker.set == set and speaker.burst > 0 then
			return true
		end
	end

	return false
end

Sermon._hold = function(self, path)
	local n = (self.holds[path] or 0) + 1

	self.holds[path] = n

	local share = mod.share_live()

	if n == 1 and share then
		share:mark_playing(path, true)
	end
end

Sermon._release = function(self, path)
	local n = (self.holds[path] or 1) - 1

	if n > 0 then
		self.holds[path] = n

		return
	end

	self.holds[path] = nil

	local share = mod.share_live()

	if share then
		share:mark_playing(path, false)
	end
end

Sermon.rehold = function(self)
	local share = mod.share_live()

	if not share then
		return
	end

	for path in pairs(self.holds) do
		share:mark_playing(path, true)
	end
end

Sermon.adopt = function(self, set, path, name, bpm, volume)
	if set.path ~= path then
		set.play_failed = nil

		for _, speaker in pairs(self.speakers) do
			if speaker.set == set then
				self:stop_audio(speaker)
			end
		end

		if set.path then
			self:_release(set.path)
		end

		if path then
			self:_hold(path)
		end
	end

	set.path = path
	set.name = name
	set.bpm = bpm
	set.volume = volume
	set.length = path and mod.jukebox and mod.jukebox:duration_of(path) or nil
end

Sermon.pick_local = function(self, set)
	local track = draw_track(set.path)

	set.playhead = 0
	set.rotate = false
	set.restart = nil
	set.track = track

	if track then
		self:adopt(set, track.path, track.name, TrackOptions.bpm_for(track), TrackOptions.volume_for(track))
	else
		self:adopt(set, nil, nil, mod._settings.bpm, DEFAULT_VOLUME)
	end

	mod.announce_track(track, set.bpm)

	log("local track: %s bpm=%s", tostring(set.name), tostring(set.bpm))
end

Sermon.prepare_local = function(self)
	local set = self:set_for(LOCAL_KEY, true)

	if set.track then
		mod.announce_track(set.track, set.bpm)
	elseif not self:set_blasting(set) then
		self:pick_local(set)
	end
end

Sermon.fallback = function(self, set, bpm)
	local track = draw_track(set.path)

	set.fallback = true
	set.pending = nil
	set.playhead = 0
	set.rotate = false

	if track then
		self:adopt(set, track.path, track.name, bpm or TrackOptions.bpm_for(track), TrackOptions.volume_for(track))
	else
		self:adopt(set, nil, nil, bpm or mod._settings.bpm, DEFAULT_VOLUME)
	end
end

Sermon.resolve_remote = function(self, set)
	local share = mod.share_live()
	local announce = share and set.account_id and share:remote(set.account_id)

	if not announce or announce.silent then
		if set.crc or not set.fallback or set.rotate then
			set.crc = nil
			set.size = nil
			self:fallback(set, nil)
		end

		return
	end

	local bpm = announce.extra and announce.extra.bpm or mod._settings.bpm
	local changed = announce.crc ~= set.crc or announce.size ~= set.size

	if not changed and not set.fallback then
		if set.rotate and not set.length then
			set.playhead = 0
		end

		set.rotate = false
		set.bpm = bpm

		return
	end

	local status, sa_path = share:status(announce.crc, announce.size)

	if not changed and status ~= "ready" then
		if set.rotate then
			self:fallback(set, bpm)
		end

		return
	end

	set.crc = announce.crc
	set.size = announce.size
	set.playhead = 0
	set.rotate = false

	if status == "ready" then
		set.fallback = false
		set.pending = nil
		self:adopt(set, sa_path, announce.name, bpm, DEFAULT_VOLUME)
	elseif status == "fetching" then
		set.fallback = false
		set.pending = true
		set.next_poll = self.clock + FETCH_POLL
		self:adopt(set, nil, announce.name, bpm, DEFAULT_VOLUME)
	else
		self:fallback(set, bpm)
	end

	log("remote track: %s status=%s bpm=%s", tostring(announce.name), tostring(status), tostring(bpm))
end

Sermon.poll_pending = function(self, set)
	if self.clock < set.next_poll then
		return
	end

	set.next_poll = self.clock + FETCH_POLL

	local share = mod.share_live()
	local status, sa_path

	if share then
		status, sa_path = share:status(set.crc, set.size)
	end

	if status == "fetching" then
		return
	end

	if status == "ready" then
		set.pending = nil
		self:adopt(set, sa_path, set.name, set.bpm, set.volume)
	else
		self:fallback(set, set.bpm)
	end

	for _, speaker in pairs(self.speakers) do
		if speaker.set == set and speaker.burst > 0 then
			local pos = source_pose(speaker)

			if pos then
				self:start_audio(speaker, pos)
			end
		end
	end
end

-- ─────────────────────────────────────────────────────────────────────

Sermon.start_audio = function(self, speaker, pos)
	local set = speaker.set
	local path = set.path
	local jukebox = mod.jukebox
	local settings = mod._settings

	if not (path and settings.audio_enabled and jukebox and jukebox.simple_audio) or speaker.audio or set.play_failed then
		return
	end

	local volume = set.volume * settings.master_volume / 100
	local start = set.playhead

	if set.length then
		start = start % set.length
	end

	local clean = jukebox:play(path, volume, start, pos)
	local muffle = clean and jukebox:play(path, volume, start, pos, LOWPASS)

	if clean or muffle then
		speaker.audio = { clean = clean, muffle = muffle }
	else
		set.play_failed = true
		report("A track could not be played: " .. tostring(set.name))
	end
end

Sermon.update_audio = function(self, speaker, forward, listener, to_viewer, dist)
	local audio = speaker.audio

	if not (audio and to_viewer) then
		return
	end

	local f = speaker.ball and 1 or math_clamp(0.5 + 0.5 * vector3_dot(forward, to_viewer), 0, 1)
	local jukebox = mod.jukebox

	jukebox:set_position(audio.clean, listener - to_viewer * (dist + FACING_PENALTY * (1 - f)))
	jukebox:set_position(audio.muffle, listener - to_viewer * (dist + FACING_PENALTY * f))
end

Sermon.stop_audio = function(self, speaker)
	local audio = speaker.audio

	if audio and mod.jukebox then
		mod.jukebox:stop(audio.clean)
		mod.jukebox:stop(audio.muffle)
	end

	speaker.audio = nil
end

Sermon.stop_all_audio = function(self)
	for _, speaker in pairs(self.speakers) do
		self:stop_audio(speaker)
	end
end

Sermon.resume_audio = function(self)
	for _, speaker in pairs(self.speakers) do
		if speaker.burst > 0 and not speaker.audio then
			local pos = source_pose(speaker)

			if pos then
				self:start_audio(speaker, pos)
			end
		end
	end
end

-- ─────────────────────────────────────────────────────────────────────

Sermon._begin = function(self, key, speaker, world, set)
	local settings = mod._settings
	local pos, forward = source_pose(speaker)

	if not pos then
		return
	end

	if self.count >= MAX_SPEAKERS then
		log("deploy refused: %d speakers stand", self.count)

		return
	end

	mod.ensure_package()

	local lights = self.Lights:new(world, PALETTE, settings.range, speaker.ball)

	speaker.lights = lights
	speaker.light_count = speaker.ball and BALL_BEAMS or settings.lights
	speaker.next_light_try = self.clock + LIGHT_RETRY
	speaker.set = set
	speaker.burst = 0
	speaker.last_beat = -1
	speaker.theta = 0

	self.speakers[key] = speaker
	self.count = self.count + 1

	if lights:spawn(pos, speaker.light_count) then
		lights:pose(pos, forward, math_rad(settings.cone_angle) * 0.5, 0, (view_of(pos, local_camera_position())))
		lights:wash(settings.idle_intensity, IDLE_COLOUR)
	elseif not self.light_failure_reported then
		self.light_failure_reported = true
		report("The lights could not be created. Music plays without them.")
	end

	log("deploy: key=%s set=%s test=%s ball=%s", tostring(key), tostring(set.key), tostring(speaker.is_test), tostring(speaker.ball))

	if speaker.ball then
		self:blast(key)
	end
end

Sermon.start_on_unit = function(self, unit, is_test, ball)
	if not (unit and unit_alive(unit)) or self.speakers[unit] or self.count >= MAX_SPEAKERS then
		return
	end

	local set

	if is_test then
		set = self:set_for(LOCAL_KEY, true)
	else
		local account_id, is_local = mod.owner_of(unit)

		if is_local then
			set = self:set_for(LOCAL_KEY, true)
		elseif account_id then
			set = self:set_for(account_id, false, account_id)
		else
			set = self:set_for(unit, false, nil, true)
		end
	end

	self:_begin(unit, { host_unit = unit, is_test = is_test or false, ball = ball or false }, Unit.world(unit), set)
end

Sermon.start_at = function(self, world, pos, forward, ball)
	self.planted_counter = self.planted_counter + 1

	self:_begin("planted_" .. self.planted_counter, {
		is_test = true,
		ball = ball or false,
		px = pos.x,
		py = pos.y,
		pz = pos.z,
		fx = forward.x,
		fy = forward.y,
		fz = forward.z,
	}, world, self:set_for(LOCAL_KEY, true))
end

Sermon.restart_set = function(self, set)
	set.playhead = 0

	for _, other in pairs(self.speakers) do
		if other.set == set and other.audio then
			local pos = source_pose(other)

			self:stop_audio(other)
			other.last_beat = -1

			if pos then
				self:start_audio(other, pos)
			end
		end
	end
end

Sermon.blast = function(self, key)
	local speaker = self.speakers[key]

	if not speaker then
		return
	end

	local pos = source_pose(speaker)

	if not pos then
		return
	end

	local set = speaker.set

	if speaker.ball and speaker.burst > 0 then
		return
	end

	if not self:set_blasting(set) then
		if not set.is_local then
			self:resolve_remote(set)
		elseif set.rotate or not set.track then
			self:pick_local(set)
		end

		if set.restart then
			set.restart = nil
			set.playhead = 0
		end
	end

	if speaker.ball then
		self:restart_set(set)
	end

	speaker.burst = speaker.ball and math_huge or mod._settings.burst
	speaker.last_beat = -1

	self:start_audio(speaker, pos)

	log("blast: key=%s set=%s playhead=%.2f", tostring(key), tostring(set.key), set.playhead)
end

Sermon.blast_all = function(self)
	local count = 0

	for key, speaker in pairs(self.speakers) do
		if not speaker.ball then
			self:blast(key)
			count = count + 1
		end
	end

	return count
end

Sermon.stop = function(self, key)
	local speaker = self.speakers[key]

	if not speaker then
		return
	end

	if speaker.lights then
		speaker.lights:despawn()
	end

	self:stop_audio(speaker)

	self.speakers[key] = nil
	self.count = self.count - 1

	local set = speaker.set
	local last = true

	for _, other in pairs(self.speakers) do
		if other.set == set then
			last = false
		end
	end

	if last then
		set.rotate = true
		set.restart = true
		set.play_failed = nil

		if set.solo then
			if set.path then
				self:_release(set.path)
			end

			self.sets[set.key] = nil
		end
	end

	log("stop: key=%s last=%s", tostring(key), tostring(last))
end

Sermon.stop_icons = function(self)
	for key, speaker in pairs(self.speakers) do
		if speaker.ball then
			self:stop(key)
		end
	end
end

Sermon.stop_all_tests = function(self)
	for key, speaker in pairs(self.speakers) do
		if speaker.is_test then
			self:stop(key)
		end
	end
end

Sermon.apply_settings = function(self)
	local settings = mod._settings

	for _, speaker in pairs(self.speakers) do
		local lights = speaker.lights
		local pos = source_pose(speaker)

		lights:set_range(settings.range)

		if pos and not speaker.ball and speaker.light_count ~= settings.lights then
			lights:despawn()
			speaker.light_count = settings.lights
			speaker.last_beat = -1
			lights:spawn(pos, speaker.light_count)
		end

		if speaker.burst <= 0 then
			lights:wash(settings.idle_intensity, IDLE_COLOUR)
		end
	end
end

Sermon.teardown = function(self)
	for key in pairs(self.speakers) do
		self:stop(key)
	end

	self.count = 0

	for _, set in pairs(self.sets) do
		if set.path then
			self:_release(set.path)
		end
	end

	self.sets = {}
	self.holds = {}
end

Sermon.update = function(self, dt)
	self.clock = self.clock + dt

	local own = self.sets[LOCAL_KEY]

	if own and own.rotate and not self:set_blasting(own) then
		self:pick_local(own)
	end

	if next(self.speakers) == nil then
		return
	end

	local settings = mod._settings
	local half_angle = math_rad(settings.cone_angle) * 0.5
	local listener = local_camera_position()

	for _, set in pairs(self.sets) do
		if self:set_blasting(set) then
			set.playhead = set.playhead + dt

			local length = set.length

			if length and set.playhead >= length then
				set.playhead = set.playhead - length
				set.rotate = true
			elseif set.path and not length then
				set.rotate = true
			end

			if set.pending then
				self:poll_pending(set)
			end
		end
	end

	for key, speaker in pairs(self.speakers) do
		local pos, forward = source_pose(speaker)
		local lights = speaker.lights
		local to_viewer, dist

		if pos then
			to_viewer, dist = view_of(pos, listener)

			if self.clock >= speaker.next_light_try and not lights:alive() then
				speaker.next_light_try = self.clock + LIGHT_RETRY
				lights:despawn()

				if lights:spawn(pos, speaker.light_count) then
					speaker.last_beat = -1

					if speaker.burst <= 0 then
						lights:wash(settings.idle_intensity, IDLE_COLOUR)
					end
				end
			end
		end

		if not pos then
			self:stop(key)
		elseif speaker.burst > 0 then
			local set = speaker.set

			speaker.burst = speaker.burst - dt
			speaker.theta = speaker.theta + BLAST_SWEEP_SPEED * dt
			lights:pose(pos, forward, half_angle, speaker.theta, to_viewer)

			if speaker.burst <= 0 then
				speaker.burst = 0
				self:stop_audio(speaker)
				lights:wash(settings.idle_intensity, IDLE_COLOUR)
			else
				local bpm = set.bpm
				local beat = math_floor(set.playhead * (bpm and bpm > 0 and bpm or DEFAULT_BPM) / 60)

				if beat ~= speaker.last_beat then
					speaker.last_beat = beat
					lights:strobe(speaker.ball and settings.icon_intensity or settings.intensity, beat, beat % 2)
				end

				self:update_audio(speaker, forward, listener, to_viewer, dist)
			end
		else
			speaker.theta = speaker.theta + IDLE_SWEEP_SPEED * dt
			lights:pose(pos, forward, half_angle, speaker.theta, to_viewer)
		end
	end
end

return Sermon
