--[[
	Name: Sisters of the Discotheque
	Author: Wobin
	Date: 12/12/2026
	Repository: https://github.com/Wobin/Sisters-of-the-Discotheque
]]--

local mod = get_mod("Sisters of the Discotheque")
mod.version = mod.get_metadata and mod:get_metadata("version") or "unknown"

local TrackOptions = mod.track_options
local MOD_PATH = TrackOptions.SCRIPT_PATH

mod._settings = {}

local function refresh_settings()
	local s = mod._settings

	s.audio_enabled = mod:get("sd_audio_enabled") ~= false
	s.master_volume = mod:get("sd_master_volume") or 100
	s.bpm = mod:get("sd_bpm") or TrackOptions.DEFAULT_BPM
	s.intensity = mod:get("sd_intensity") or 5
	s.idle_intensity = mod:get("sd_idle_intensity") or 1
	s.icon_intensity = mod:get("sd_icon_intensity") or 10
	s.burst = mod:get("sd_burst") or 2
	s.cone_angle = mod:get("sd_cone_angle") or 50
	s.range = mod:get("sd_range") or 12.5
	s.lights = mod:get("sd_lights") or 5
	s.icon = mod:get("sd_icon") ~= false
	s.mute_sermon = mod:get("sd_mute_sermon") and true or false
	s.hear = mod:get("sd_share_hear_others") ~= false
	s.announce = mod:get("sd_share_announce") ~= false
	s.debug = mod:get("sd_debug") and true or false

	local mb = mod:get("sd_share_max_download_mb")

	if type(mb) ~= "number" or mb ~= mb then
		mb = TrackOptions.DEFAULT_DOWNLOAD_MB
	elseif mb < TrackOptions.MIN_DOWNLOAD_MB then
		mb = TrackOptions.MIN_DOWNLOAD_MB
	elseif mb > TrackOptions.MAX_DOWNLOAD_MB then
		mb = TrackOptions.MAX_DOWNLOAD_MB
	end

	s.max_fetch_bytes = mb * 1024 * 1024
end

refresh_settings()

local DS_PATH = MOD_PATH .. "modules/disco_share/"
local DiscoShare = mod:io_dofile(DS_PATH .. "disco_share")(function(name) return mod:io_dofile(DS_PATH .. name) end)
local ShareExtra = mod:io_dofile(MOD_PATH .. "modules/ShareExtra")
local ConeLights = mod:io_dofile(MOD_PATH .. "modules/conelights")
local Jukebox = mod:io_dofile(MOD_PATH .. "modules/jukebox")
local Sermon = mod:io_dofile(MOD_PATH .. "modules/sermon")

local Managers = Managers
local Unit = Unit
local ScriptUnit = ScriptUnit
local Vector3 = Vector3
local Quaternion = Quaternion
local pairs = pairs
local pcall = pcall
local type = type
local tostring = tostring
local rawget = rawget
local setmetatable = setmetatable
local string_gsub = string.gsub
local string_sub = string.sub
local unit_alive = Unit.alive

local LIGHT_PACKAGE = ConeLights.LIGHT_UNIT
local SHARE_CHANNEL = "SistersOfTheDiscotheque.share"
local SHARE_MOD_DIR = TrackOptions.MOD_DIR
local BROADCASTER_TEMPLATE = "scripts/extension_systems/unit_templates/dauntless_buff_drone_unit_template"
local ICON_TEMPLATE = "scripts/extension_systems/unit_templates/dauntless_banner_unit_template"
local PREDICTED_UNIT_EXTENSION = "scripts/extension_systems/predicted_unit_spawner/predicted_unit_extension"
local FX_SYSTEM = "scripts/extension_systems/fx/fx_system"
local table_remove = table.remove
local BLAST_TEMPLATE = "dauntless_buff_drone_indicator"
local SISTER_ARCHETYPE = "dauntless"
local RUN_STATE = "GameplayStateRun"
local SONG_PREFIX = TrackOptions.SONG_PREFIX
local JOIN_GRACE = 5
local WEAK_KEYS = { __mode = "k" }
local SERMON_SOUNDS = {}
local HOOK_PARAMS = {
	husk_init = 6,
	local_init = 10,
	client_consumed = 3,
	server_consumed = 3,
	client_unconsume = 1,
	rpc_start_template_effect = 11,
	start_template_effect = 7,
}

local Mods = rawget(_G, "Mods")
local debug_lib = rawget(_G, "debug") or (Mods and Mods.lua and Mods.lua.debug)
local persist = mod:persistent_table("state")

persist.kind_by_unit = persist.kind_by_unit or setmetatable({}, WEAK_KEYS)
persist.placed = persist.placed or setmetatable({}, WEAK_KEYS)

mod.sermon_sounds = SERMON_SOUNDS
mod.hook_params = HOOK_PARAMS

local function log(fmt, ...)
	if mod._settings.debug then
		mod:info(fmt, ...)
	end
end

local function plain(text)
	return (string_gsub(tostring(text), "%%", ""))
end

local function is_enabled()
	return mod:is_enabled() ~= false
end

local function in_gameplay()
	return Managers.state and Managers.state.game_mode ~= nil
end

-- ─────────────────────────────────────────────────────────────────────

local function apply_sermon_mute(force_off)
	local sa = mod.simple_audio
	local want = not force_off and mod._settings.mute_sermon and mod._active or false

	if want == (mod._sermon_muted or false) or #SERMON_SOUNDS == 0 or not (sa and sa.silence_sounds and sa.unsilence_sounds) then
		return
	end

	if want then
		sa.silence_sounds(SERMON_SOUNDS)
	else
		sa.unsilence_sounds(SERMON_SOUNDS)
	end

	mod._sermon_muted = want
	log("sermon mute: %s", tostring(want))
end

-- ─────────────────────────────────────────────────────────────────────

mod.ensure_package = function()
	local packages = Managers.package

	if persist.package_handle or not packages then
		return
	end

	local ok, handle = pcall(packages.load, packages, LIGHT_PACKAGE, "Sisters of the Discotheque")

	if ok and handle then
		persist.package_handle = handle
	elseif not mod._package_failure_reported then
		mod._package_failure_reported = true
		mod:info("%s", "The light package could not be loaded. The lights may be missing.")
	end

	log("ensure_package: ok=%s result=%s", tostring(ok), tostring(handle))
end

-- ─────────────────────────────────────────────────────────────────────

local function hear_enabled()
	return mod._settings.hear and mod.simple_audio ~= nil
end

local function announce_enabled()
	return mod._settings.announce
end

local function max_fetch_bytes()
	return mod._settings.max_fetch_bytes
end

local function astropath_api()
	local astropath = get_mod("Astropath")

	return astropath and astropath.api
end

mod.share_live = function()
	local share = mod.share

	return share and share.available and share or nil
end

mod.owner_of = function(unit)
	return DiscoShare.owner_account_of_unit(unit)
end

mod.announce_track = function(track, bpm)
	local share = mod.share_live()

	if not share then
		return
	end

	if not track or not announce_enabled() or not mod._is_sister then
		share:announce(nil)

		return
	end

	share:announce({
		name = track.name,
		path = track.path,
		silent = false,
		extra = { bpm = bpm },
	})
end

local function shutdown_share()
	local share = mod.share

	if share then
		share:shutdown()
	end

	mod.share = nil
end

local function create_share()
	shutdown_share()

	if not mod._active then
		return
	end

	local share = DiscoShare.new(mod, {
		channel_id = SHARE_CHANNEL,
		mod_dir = SHARE_MOD_DIR,
		extensions = TrackOptions.EXTENSIONS,
		extra = ShareExtra,
		hear = hear_enabled,
		announce = announce_enabled,
		max_fetch_bytes = max_fetch_bytes,
		astropath_api_or_nil = astropath_api(),
	})

	mod.share = share

	if share.available then
		share:set_tracks(TrackOptions.tracks)

		if mod.sermon then
			mod.sermon:rehold()
		end
	end
end

local function revive_share()
	if not mod.share_live() and astropath_api() then
		create_share()
	end
end

-- ─────────────────────────────────────────────────────────────────────

mod.pending_broadcasters = {}
mod.pending_blasts = {}
mod.pending_icons = {}
mod.pending_stops = {}

mod.on_broadcaster_deployed = function(unit)
	if unit then
		mod.pending_broadcasters[#mod.pending_broadcasters + 1] = unit
	end
end

mod.on_broadcaster_blast = function(unit)
	if unit then
		mod.pending_blasts[#mod.pending_blasts + 1] = unit
	end
end

mod.on_icon_placed = function(unit)
	if unit then
		mod.pending_icons[#mod.pending_icons + 1] = unit
	end
end

mod.kind_by_unit = persist.kind_by_unit

local function signature_matches(fn, count)
	local getinfo = debug_lib and debug_lib.getinfo
	local info = getinfo and getinfo(fn, "u")

	if not (info and info.nparams) or (info.isvararg and info.nparams == 0) then
		return true
	end

	return info.nparams == count
end

local function hook_checked(object, name, handler)
	local fn = object[name]

	if type(fn) ~= "function" then
		return false
	end

	if not signature_matches(fn, HOOK_PARAMS[name]) then
		if not mod._signature_reported then
			mod._signature_reported = true
			mod:info("%s", "A game update changed a function this mod relies on. Some effects are turned off until the mod is updated.")
		end

		log("hook refused: %s", tostring(name))

		return false
	end

	mod:hook_safe(object, name, handler)

	return true
end

local function tag_template(path, kind)
	mod:hook_require(path, function(template)
		if type(template) ~= "table" then
			return
		end

		local function tag(unit)
			if unit then
				mod.kind_by_unit[unit] = kind
			end
		end

		hook_checked(template, "husk_init", tag)
		hook_checked(template, "local_init", tag)
	end)
end

mod.on_unit_consumed = function(unit)
	local kind = unit and mod.kind_by_unit[unit]

	if not kind then
		return
	end

	persist.placed[unit] = kind

	if kind == "broadcaster" then
		mod.on_broadcaster_deployed(unit)
	else
		mod.on_icon_placed(unit)
	end
end

local function drop_queued(queue, unit)
	for i = #queue, 1, -1 do
		if queue[i] == unit then
			table_remove(queue, i)
		end
	end
end

mod.on_unit_unconsumed = function(unit)
	if unit and persist.placed[unit] then
		persist.placed[unit] = nil
		drop_queued(mod.pending_broadcasters, unit)
		drop_queued(mod.pending_icons, unit)
		drop_queued(mod.pending_blasts, unit)
		mod.pending_stops[#mod.pending_stops + 1] = unit
	end
end

local function readopt(icons_only)
	for unit, kind in pairs(persist.placed) do
		if unit_alive(unit) then
			if kind == "icon" then
				mod.on_icon_placed(unit)
			elseif not icons_only then
				mod.on_broadcaster_deployed(unit)
			end
		end
	end
end

mod.on_template_effect = function(template_id, unit_id)
	local lookup = rawget(_G, "NetworkLookup")
	local names = type(lookup) == "table" and lookup.effect_templates

	if not names or template_id == nil or rawget(names, template_id) ~= BLAST_TEMPLATE or unit_id == nil then
		return
	end

	local state = Managers.state
	local spawner = state and state.unit_spawner
	local unit = spawner and spawner:unit(unit_id)

	if not unit then
		return
	end

	mod.on_broadcaster_deployed(unit)

	local age = mod._gameplay_age

	if age and age >= JOIN_GRACE then
		mod.on_broadcaster_blast(unit)
	end
end

mod.on_server_effect = function(template, unit)
	if type(template) ~= "table" or template.name ~= BLAST_TEMPLATE or not unit then
		return
	end

	mod.on_broadcaster_deployed(unit)
	mod.on_broadcaster_blast(unit)
end

mod.install_hooks = function()
	tag_template(BROADCASTER_TEMPLATE, "broadcaster")
	tag_template(ICON_TEMPLATE, "icon")

	mod:hook_require(PREDICTED_UNIT_EXTENSION, function(PredictedUnitExtension)
		if type(PredictedUnitExtension) ~= "table" then
			return
		end

		local function consumed(self)
			mod.on_unit_consumed(self._unit)
		end

		hook_checked(PredictedUnitExtension, "client_consumed", consumed)
		hook_checked(PredictedUnitExtension, "server_consumed", consumed)
		hook_checked(PredictedUnitExtension, "client_unconsume", function(self)
			mod.on_unit_unconsumed(self._unit)
		end)
	end)

	mod:hook_require(FX_SYSTEM, function(FxSystem)
		if type(FxSystem) ~= "table" then
			return
		end

		hook_checked(FxSystem, "rpc_start_template_effect", function(_, _, _, _, template_id, unit_id)
			mod.on_template_effect(template_id, unit_id)
		end)
		hook_checked(FxSystem, "start_template_effect", function(_, template, unit)
			mod.on_server_effect(template, unit)
		end)
	end)
end

mod.install_hooks()

-- ─────────────────────────────────────────────────────────────────────

local function local_archetype()
	local player = Managers.player and Managers.player:local_player_safe(1)

	if not (player and player.archetype_name) then
		return nil
	end

	return player:archetype_name()
end

local function prepare_when_known()
	local archetype = local_archetype()

	if not archetype then
		return
	end

	mod._prepare_pending = nil
	mod._is_sister = archetype == SISTER_ARCHETYPE

	if not mod._is_sister then
		mod.announce_track(nil)
	elseif mod.sermon then
		mod.sermon:prepare_local()
	end
end

local function enter_gameplay(joined)
	if not mod._active then
		return
	end

	mod._gameplay_age = joined and 0 or JOIN_GRACE
	mod._prepare_pending = true
	mod._is_sister = nil
	mod.ensure_package()

	if mod.jukebox then
		mod.jukebox:warm()
	end

	revive_share()

	if not joined then
		readopt(false)
	end
end

local function stop_sample()
	if mod.sample_id and mod.jukebox then
		mod.jukebox:stop(mod.sample_id)
	end

	mod.sample_id = nil
end

local function clear(list)
	for i = #list, 1, -1 do
		list[i] = nil
	end
end

local function teardown(level_ended)
	stop_sample()
	clear(mod.pending_broadcasters)
	clear(mod.pending_blasts)
	clear(mod.pending_icons)
	clear(mod.pending_stops)

	mod._gameplay_age = nil
	mod._prepare_pending = nil

	if level_ended then
		persist.kind_by_unit = setmetatable({}, WEAK_KEYS)
		persist.placed = setmetatable({}, WEAK_KEYS)
		mod.kind_by_unit = persist.kind_by_unit
	end

	if mod.sermon then
		mod.sermon:teardown()
	end
end

mod.on_all_mods_loaded = function()
	mod._active = is_enabled()
	mod.simple_audio = get_mod("SimpleAudio")
	mod.jukebox = Jukebox:new(mod.simple_audio, TrackOptions.tracks)
	mod.sermon = Sermon:new(ConeLights)

	mod:info("Sisters of the Discotheque " .. tostring(mod.version) .. " loaded")
	mod:info("disco_share " .. tostring(DiscoShare.VERSION))

	apply_sermon_mute()

	if in_gameplay() then
		enter_gameplay(false)
	end
end

mod.on_setting_changed = function(setting_id)
	if type(setting_id) == "string" and string_sub(setting_id, 1, #SONG_PREFIX) == SONG_PREFIX then
		return
	end

	local had_icon = mod._settings.icon
	local had_audio = mod._settings.audio_enabled

	refresh_settings()

	local sermon = mod.sermon

	if not (sermon and mod._active) then
		return
	end

	apply_sermon_mute()

	if not mod._settings.audio_enabled then
		sermon:stop_all_audio()
	elseif not had_audio then
		sermon:resume_audio()
	end

	if not mod._settings.icon then
		sermon:stop_icons()
	elseif not had_icon then
		readopt(true)
	end

	sermon:apply_settings()

	if mod._is_sister and (setting_id == "sd_share_announce" or setting_id == "sd_audio_enabled") then
		sermon:prepare_local()
	end
end

mod.on_game_state_changed = function(status, state_name)
	if state_name == RUN_STATE then
		if status == "enter" and mod._gameplay_age then
			mod._gameplay_age = 0
		end

		return
	end

	if state_name ~= "StateGameplay" then
		return
	end

	if status == "enter" then
		enter_gameplay(true)
	elseif status == "exit" then
		teardown(true)
	end
end

mod.update = function(dt)
	local sermon = mod.sermon

	if not (sermon and mod._active) then
		return
	end

	local age = mod._gameplay_age

	if age then
		mod._gameplay_age = age + dt
	end

	if mod._prepare_pending then
		prepare_when_known()
	end

	local stops = mod.pending_stops

	for i = #stops, 1, -1 do
		sermon:stop(stops[i])
		stops[i] = nil
	end

	local share = mod.share

	if share then
		share:update(dt)
	end

	local pending = mod.pending_broadcasters

	for i = #pending, 1, -1 do
		sermon:start_on_unit(pending[i], false)
		pending[i] = nil
	end

	local icons = mod.pending_icons
	local icon_enabled = mod._settings.icon

	for i = #icons, 1, -1 do
		if icon_enabled then
			sermon:start_on_unit(icons[i], false, true)
		end

		icons[i] = nil
	end

	local blasts = mod.pending_blasts

	for i = #blasts, 1, -1 do
		sermon:blast(blasts[i])
		blasts[i] = nil
	end

	sermon:update(dt)
end

mod.on_enabled = function(initial_call)
	if initial_call then
		return
	end

	mod._active = true
	apply_sermon_mute()

	if mod.sermon and in_gameplay() then
		enter_gameplay(false)
	end
end

local function deactivate()
	mod._active = false
	apply_sermon_mute(true)
	teardown(false)
	shutdown_share()
end

mod.on_disabled = deactivate
mod.on_unload = deactivate

-- ─────────────────────────────────────────────────────────────────────

mod.report_no_tracks = function()
	mod:echo("%s", plain("No tracks loaded: " .. tostring(TrackOptions.scan_error or "unknown")))
end

mod.preview_selected_track = function()
	if not mod.jukebox then
		return
	end

	if mod.sample_id then
		stop_sample()

		return
	end

	local track = TrackOptions.selected_track()

	if not track then
		return
	end

	local volume = TrackOptions.volume_for(track) * mod._settings.master_volume / 100

	mod.sample_id = mod.jukebox:play_sample(track.path, volume, function()
		mod.sample_id = nil
	end)
end

-- ─────────────────────────────────────────────────────────────────────

local function local_player_unit()
	local player = Managers.player and Managers.player:local_player_safe(1)
	local unit = player and player.player_unit

	if unit and unit_alive(unit) then
		return unit, player
	end
end

local function find_target_units(player_unit)
	local units = {}
	local bots = Managers.player and Managers.player:bot_players()

	if bots then
		for _, bot in pairs(bots) do
			if bot.player_unit and unit_alive(bot.player_unit) then
				units[#units + 1] = bot.player_unit
			end
		end
	end

	local targeting = ScriptUnit.has_extension(player_unit, "smart_targeting_system")
	local data = targeting and targeting:targeting_data()
	local target = data and data.unit

	if target and unit_alive(target) then
		units[#units + 1] = target
	end

	return units
end

mod:command("sd_test", mod:localize("sd_test_desc"), function(arg)
	local sermon = mod.sermon

	if not sermon then
		return
	end

	if arg == "off" then
		sermon:stop_all_tests()
		mod:echo(mod:localize("sd_test_off"))

		return
	end

	if arg == "blast" then
		if sermon:blast_all() == 0 then
			mod:echo(mod:localize("sd_test_no_speaker"))
		end

		return
	end

	local icon = arg == "icon"

	if icon and not mod._settings.icon then
		mod:echo(mod:localize("sd_test_icon_disabled"))

		return
	end

	local player_unit, player = local_player_unit()

	if not player_unit then
		mod:echo(mod:localize("sd_test_no_player"))

		return
	end

	if arg == "target" then
		local units = find_target_units(player_unit)

		if #units == 0 then
			mod:echo(mod:localize("sd_test_no_target"))

			return
		end

		for i = 1, #units do
			sermon:start_on_unit(units[i], true)
		end

		mod:echo(mod:localize("sd_test_on"))

		return
	end

	local forward = Quaternion.forward(Unit.world_rotation(player_unit, 1))
	local cam = Managers.state and Managers.state.camera
	local vp = player.viewport_name

	if cam and vp and cam:has_viewport(vp) and cam:has_camera(vp) then
		local view = Quaternion.forward(cam:camera_rotation(vp))
		local flat = Vector3(view.x, view.y, 0)

		if Vector3.length(flat) > 0.01 then
			forward = Vector3.normalize(flat)
		end
	end

	sermon:start_at(Unit.world(player_unit), Unit.world_position(player_unit, 1), forward, icon)
	mod:echo(mod:localize(icon and "sd_test_icon_on" or "sd_test_on"))
end)
