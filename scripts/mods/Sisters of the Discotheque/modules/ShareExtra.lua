local mod = get_mod("Sisters of the Discotheque")

local TrackOptions = mod.track_options

local M = {}

local math_floor = math.floor
local tonumber = tonumber

local DEFAULT_BPM = TrackOptions.DEFAULT_BPM
local MIN_BPM = TrackOptions.MIN_BPM
local MAX_BPM = TrackOptions.MAX_BPM

M.encode = function(writer, x)
	local bpm = tonumber(x.bpm) or DEFAULT_BPM

	if bpm < MIN_BPM then
		bpm = MIN_BPM
	end

	if bpm > MAX_BPM then
		bpm = MAX_BPM
	end

	writer:u16(math_floor(bpm + 0.5))
end

M.decode = function(reader)
	local bpm = reader:u16()

	if not reader:ok() then
		return nil
	end

	if bpm < MIN_BPM then
		bpm = MIN_BPM
	elseif bpm > MAX_BPM then
		bpm = MAX_BPM
	end

	return { bpm = bpm }
end

return M
