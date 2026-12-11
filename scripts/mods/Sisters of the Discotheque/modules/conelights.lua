local mod = get_mod("Sisters of the Discotheque")

local Unit = Unit
local World = World
local Light = Light
local Vector3 = Vector3
local Quaternion = Quaternion
local math_pi = math.pi
local math_sin = math.sin
local math_cos = math.cos
local pcall = pcall

local unit_alive = Unit.alive
local unit_light = Unit.light
local unit_set_local_position = Unit.set_local_position
local unit_set_local_rotation = Unit.set_local_rotation
local unit_num_meshes = Unit.num_meshes
local unit_set_mesh_visibility = Unit.set_mesh_visibility
local world_update_unit = World.update_unit
local world_spawn_unit_ex = World.spawn_unit_ex
local world_destroy_unit = World.destroy_unit
local quaternion_identity = Quaternion.identity
local quaternion_look = Quaternion.look
local quaternion_rotate = Quaternion.rotate
local vector3_up = Vector3.up
local vector3_normalize = Vector3.normalize
local vector3_dot = Vector3.dot
local light_set_enabled = Light.set_enabled
local light_set_intensity = Light.set_intensity
local light_set_ies_profile = Light.set_ies_profile
local light_set_color_filter = Light.set_color_filter
local light_set_spot_reflector = Light.set_spot_reflector
local light_set_casts_shadows = Light.set_casts_shadows
local light_set_falloff_start = Light.set_falloff_start
local light_set_falloff_end = Light.set_falloff_end
local light_set_spot_angle_start = Light.set_spot_angle_start
local light_set_spot_angle_end = Light.set_spot_angle_end
local light_set_volumetric_intensity = Light.set_volumetric_intensity

local LIGHT_UNIT = "content/weapons/player/attachments/flashlights/flashlight_01/flashlight_01"
local IES_PROFILE = "content/environment/ies_profiles/narrow/flashlight_custom_03"

local SPOT_START = 2 / 180 * math_pi
local SPOT_END = 18 / 180 * math_pi
local FALLOFF_START = 0
local VOLUMETRIC = 0.2

local SWEEP_AMP = 8 / 180 * math_pi
local SWEEP_PHASE_STEP = 1.7
local PITCH_BIAS = 0.05
local PITCH_AMP = 0.18
local PITCH_FREQ = 0.7
local PITCH_PHASE_STEP = 1.3
local DIM_FACTOR = 0.12

local FACE_ON_FACTOR = 0.1
local FACE_ON_FULL = math.cos(12 / 180 * math_pi)
local FACE_ON_NONE = math.cos(30 / 180 * math_pi)

local BALL_TILT = 0.9
local BALL_TILT_FREQ = 0.5
local BALL_TILT_PHASE_STEP = 2.4

local function log(fmt, ...)
	if mod._settings.debug then
		mod:info(fmt, ...)
	end
end

local ConeLights = class("SistersDiscothequeConeLights")

ConeLights.LIGHT_UNIT = LIGHT_UNIT

ConeLights.init = function(self, world, palette, range, ball)
	self.world = world
	self.ball = ball or false
	self.palette = palette
	self.range = range
	self.lights = {}
	self.count = 0
	self.spawned = false
end

local function set_colour(light, colour)
	light_set_color_filter(light, Vector3(colour[1], colour[2], colour[3]))
end

local function configure_light(light, colour, range)
	light_set_enabled(light, true)
	light_set_casts_shadows(light, false)
	light_set_spot_reflector(light, true)
	light_set_ies_profile(light, IES_PROFILE)
	light_set_spot_angle_start(light, SPOT_START)
	light_set_spot_angle_end(light, SPOT_END)
	light_set_falloff_start(light, FALLOFF_START)
	light_set_falloff_end(light, range)
	light_set_volumetric_intensity(light, VOLUMETRIC)
	light_set_intensity(light, 0)
	set_colour(light, colour)
end

ConeLights.spawn = function(self, pos, count)
	if self.spawned then
		return true
	end

	local rot = quaternion_identity()
	local palette = self.palette
	local made = 0

	for i = 1, count do
		local ok, light_unit = pcall(world_spawn_unit_ex, self.world, LIGHT_UNIT, nil, pos, rot)

		if ok and light_unit then
			local light = unit_light(light_unit, 1)

			if light then
				configure_light(light, palette[(i - 1) % #palette + 1], self.range)
			end

			for mesh = 1, unit_num_meshes(light_unit) do
				unit_set_mesh_visibility(light_unit, mesh, false)
			end

			world_update_unit(self.world, light_unit)

			self.lights[i] = { unit = light_unit, light = light }
			made = made + 1
		else
			log("conelights: spawn failed index=%d", i)
		end
	end

	self.count = count
	self.spawned = made > 0

	return self.spawned
end

ConeLights.set_range = function(self, range)
	if range == self.range then
		return
	end

	self.range = range

	for i = 1, self.count do
		local e = self.lights[i]

		if e and e.light and unit_alive(e.unit) then
			light_set_falloff_end(e.light, range)
		end
	end
end

-- ─────────────────────────────────────────────────────────────────────

local function apply_face_on(e, dir, to_viewer)
	local scale = 1

	if to_viewer then
		local t = (vector3_dot(dir, to_viewer) - FACE_ON_NONE) / (FACE_ON_FULL - FACE_ON_NONE)

		t = t < 0 and 0 or t > 1 and 1 or t
		scale = 1 - t * (1 - FACE_ON_FACTOR)
	end

	if e.light and scale ~= e.scale then
		e.scale = scale
		light_set_intensity(e.light, (e.base or 0) * scale)
		light_set_volumetric_intensity(e.light, VOLUMETRIC * (1 - (1 - scale) / (1 - FACE_ON_FACTOR)))
	end
end

ConeLights.pose_ball = function(self, pos, theta, to_viewer)
	local up = vector3_up()
	local n = self.count
	local step = 2 * math_pi / n

	for i = 1, n do
		local e = self.lights[i]

		if e and unit_alive(e.unit) then
			local yaw = theta + i * step
			local tilt = BALL_TILT * math_sin(theta * BALL_TILT_FREQ + i * BALL_TILT_PHASE_STEP)
			local dir = vector3_normalize(Vector3(math_cos(yaw), math_sin(yaw), tilt))

			unit_set_local_position(e.unit, 1, pos)
			unit_set_local_rotation(e.unit, 1, quaternion_look(dir, up))
			apply_face_on(e, dir, to_viewer)
		end
	end
end

ConeLights.pose = function(self, pos, forward, half_angle, theta, to_viewer)
	if self.ball then
		self:pose_ball(pos, theta, to_viewer)

		return
	end

	local up = vector3_up()
	local n = self.count
	local span = n > 1 and (2 * half_angle) / (n - 1) or 0

	for i = 1, n do
		local e = self.lights[i]

		if e and unit_alive(e.unit) then
			local fan = n > 1 and (-half_angle + (i - 1) * span) or 0
			local yaw = fan + SWEEP_AMP * math_sin(theta + i * SWEEP_PHASE_STEP)
			local pitch = PITCH_BIAS + PITCH_AMP * math_sin(theta * PITCH_FREQ + i * PITCH_PHASE_STEP)
			local flat = quaternion_rotate(Quaternion(up, yaw), forward)
			local dir = vector3_normalize(flat + up * pitch)

			unit_set_local_position(e.unit, 1, pos)
			unit_set_local_rotation(e.unit, 1, quaternion_look(dir, up))

			apply_face_on(e, dir, to_viewer)
		end
	end
end

ConeLights.strobe = function(self, intensity, cycle, parity)
	local palette = self.palette
	local size = #palette
	local ball = self.ball

	for i = 1, self.count do
		local e = self.lights[i]

		if e and e.light and unit_alive(e.unit) then
			local lit = ball or (i + parity) % 2 == 0

			e.base = lit and intensity or intensity * DIM_FACTOR
			light_set_intensity(e.light, e.base * (e.scale or 1))
			set_colour(e.light, palette[(cycle + i - 1) % size + 1])
		end
	end
end

ConeLights.wash = function(self, intensity, colour)
	for i = 1, self.count do
		local e = self.lights[i]

		if e and e.light and unit_alive(e.unit) then
			e.base = intensity
			light_set_intensity(e.light, intensity * (e.scale or 1))
			set_colour(e.light, colour)
		end
	end
end

ConeLights.alive = function(self)
	if not self.spawned then
		return false
	end

	for i = 1, self.count do
		local e = self.lights[i]

		if e and unit_alive(e.unit) then
			return true
		end
	end

	return false
end

ConeLights.despawn = function(self)
	for i = 1, self.count do
		local e = self.lights[i]

		if e and unit_alive(e.unit) then
			pcall(world_destroy_unit, self.world, e.unit)
		end

		self.lights[i] = nil
	end

	self.count = 0
	self.spawned = false
end

return ConeLights
