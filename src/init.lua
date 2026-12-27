-- Deerma Humidifier JSQ2W — SmartThings Edge driver.
--
-- Local control of deerma.humidifier.jsq2w over the MIoT protocol (see miot.lua).
-- Written from the published MIoT specification for this model; the custom
-- capabilities live in this account's own namespace.
--
--   urn:miot-spec-v2:device:humidifier:0000A00E:deerma-jsq2w:2
--
--   siid 2  humidifier : 1 power(bool RW) 2 fault(uint R) 5 fan-level(1-4 RW)
--                        6 target-humidity(40-70 RW) 7 status(1=idle 2=busy R)
--                        8 mode(0=none 1=constant RW)
--   siid 3  environment: 1 relative-humidity(% R) 7 temperature(C R)
--   siid 5  alarm      : 1 buzzer(bool RW)
--   siid 6  light      : 1 indicator(bool RW)
--   siid 7  custom     : 1 tank-filled(bool R) 2 water-shortage(bool R)
--                        6 overwet-protect(bool RW)

local capabilities = require "st.capabilities"
local Driver = require "st.driver"
local discovery = require "discovery"
local miot = require "miot"

local NS = "valleyresearch51028."
local cap = {
  mode    = capabilities[NS .. "deermaHumidifierMode"],
  fan     = capabilities[NS .. "deermaHumidifierFanLevel"],
  buzzer  = capabilities[NS .. "deermaHumidifierBuzzer"],
  light   = capabilities[NS .. "deermaHumidifierIndicatorLight"],
  overwet = capabilities[NS .. "deermaHumidifierOverwetProtect"],
  target  = capabilities[NS .. "deermaHumidifierTargetHumidity"],
  fault   = capabilities[NS .. "deermaHumidifierFault"],
  tank    = capabilities[NS .. "deermaHumidifierTank"],
  low     = capabilities[NS .. "deermaHumidifierLowWater"],
  status  = capabilities[NS .. "deermaHumidifierStatus"],
}

local PROFILE = "deerma-humidifier-jsq2w-v2"
local POLL_TIMER = "poll_timer"
local DEFAULT_POLL = 60

-- MIoT addresses
local HUM, ENV, ALARM, LIGHT, CUSTOM = 2, 3, 5, 6, 7
local P_POWER, P_FAULT, P_FAN, P_TARGET, P_STATUS, P_MODE = 1, 2, 5, 6, 7, 8
local P_HUMIDITY, P_TEMPERATURE = 1, 7
local P_BUZZER, P_LIGHT = 1, 1
local P_TANK, P_LOWWATER, P_OVERWET = 1, 2, 6

-- value maps
local FAN_FROM   = { [1] = "level1", [2] = "level2", [3] = "level3", [4] = "level4" }
local FAN_TO     = { level1 = 1, level2 = 2, level3 = 3, level4 = 4 }
local MODE_FROM  = { [0] = "none", [1] = "constantHumidity" }
local MODE_TO    = { none = 0, constantHumidity = 1 }
local STATUS_FROM = { [1] = "idle", [2] = "busy" }
local FAULT_FROM  = { [0] = "noFaults", [1] = "insufficientWater", [2] = "waterSeparation" }

local function on_off(b) return b and "on" or "off" end

-- Read ip/token from preferences; nil unless both look valid.
local function config(device)
  local ip = device.preferences.ipAddress
  local token = device.preferences.token
  if ip and ip ~= "" and token and #token == 32 then
    return ip, token
  end
end

-- One dispatch entry per polled property, keyed by siid*100+piid.
local function addr(siid, piid) return siid * 100 + piid end
local EMIT = {
  [addr(HUM, P_POWER)]        = function(d, v) d:emit_event(capabilities.switch.switch(on_off(v))) end,
  [addr(HUM, P_FAULT)]        = function(d, v) local x = FAULT_FROM[v]; if x then d:emit_event(cap.fault.fault({ value = x })) end end,
  [addr(HUM, P_FAN)]          = function(d, v) local x = FAN_FROM[v]; if x then d:emit_event(cap.fan.fanLevel({ value = x })) end end,
  [addr(HUM, P_TARGET)]       = function(d, v) d:emit_event(cap.target.targetHumidity({ value = v, unit = "%" })) end,
  [addr(HUM, P_STATUS)]       = function(d, v) local x = STATUS_FROM[v]; if x then d:emit_event(cap.status.status({ value = x })) end end,
  [addr(HUM, P_MODE)]         = function(d, v) local x = MODE_FROM[v]; if x then d:emit_event(cap.mode.mode({ value = x })) end end,
  [addr(ENV, P_HUMIDITY)]     = function(d, v) d:emit_event(capabilities.relativeHumidityMeasurement.humidity(v)) end,
  [addr(ENV, P_TEMPERATURE)]  = function(d, v) d:emit_event(capabilities.temperatureMeasurement.temperature({ value = v, unit = "C" })) end,
  [addr(ALARM, P_BUZZER)]     = function(d, v) d:emit_event(cap.buzzer.buzzer({ value = on_off(v) })) end,
  [addr(LIGHT, P_LIGHT)]      = function(d, v) d:emit_event(cap.light.indicatorLight({ value = on_off(v) })) end,
  [addr(CUSTOM, P_TANK)]      = function(d, v) d:emit_event(cap.tank.tankFilled({ value = on_off(v) })) end,
  [addr(CUSTOM, P_LOWWATER)]  = function(d, v) d:emit_event(cap.low.lowWater({ value = on_off(v) })) end,
  [addr(CUSTOM, P_OVERWET)]   = function(d, v) d:emit_event(cap.overwet.overwetProtect({ value = on_off(v) })) end,
}

-- Properties requested every poll, in dashboard-useful order.
local POLL_PROPS = {
  { siid = HUM, piid = P_POWER },      { siid = HUM, piid = P_FAULT },
  { siid = HUM, piid = P_FAN },        { siid = HUM, piid = P_TARGET },
  { siid = HUM, piid = P_STATUS },     { siid = HUM, piid = P_MODE },
  { siid = ENV, piid = P_HUMIDITY },   { siid = ENV, piid = P_TEMPERATURE },
  { siid = ALARM, piid = P_BUZZER },   { siid = LIGHT, piid = P_LIGHT },
  { siid = CUSTOM, piid = P_TANK },    { siid = CUSTOM, piid = P_LOWWATER },
  { siid = CUSTOM, piid = P_OVERWET },
}

local function poll(device)
  local ip, token = config(device)
  if not ip then return end

  local ok, response = pcall(miot.gets, device, ip, token, POLL_PROPS)
  if not ok or not response or not response.result then return end

  for _, r in ipairs(response.result) do
    if r.code == 0 then
      local fn = EMIT[addr(r.siid, r.piid)]
      if fn then fn(device, r.value) end
    end
  end
end

local function start_polling(device)
  local interval = device.preferences.pollingInterval or DEFAULT_POLL
  local timer = device.thread:call_on_schedule(interval, function() pcall(poll, device) end, "Polling")
  device:set_field(POLL_TIMER, timer)
end

local function stop_polling(device)
  local timer = device:get_field(POLL_TIMER)
  if timer then
    device.thread:cancel_timer(timer)
    device:set_field(POLL_TIMER, nil)
  end
end

-- Re-poll shortly after a write so the UI reflects the device, not our guess.
local function write(device, siid, piid, value)
  local ip, token = config(device)
  if not ip then return false end
  return (pcall(miot.set, device, ip, token, siid, piid, value))
end

local function soon(device) device.thread:call_with_delay(1, function() pcall(poll, device) end) end

-- capability command handlers
local function on_handler(_, device)
  if write(device, HUM, P_POWER, true) then
    device:emit_event(capabilities.switch.switch.on()); soon(device)
  end
end

local function off_handler(_, device)
  if write(device, HUM, P_POWER, false) then
    device:emit_event(capabilities.switch.switch.off())
  end
end

local function fan_handler(_, device, command)
  local level = command.args.fanLevel
  local raw = FAN_TO[level]
  if raw and write(device, HUM, P_FAN, raw) then
    device:emit_event(cap.fan.fanLevel({ value = level }))
  end
end

local function mode_handler(_, device, command)
  local mode = command.args.mode
  local raw = MODE_TO[mode]
  if raw ~= nil and write(device, HUM, P_MODE, raw) then
    device:emit_event(cap.mode.mode({ value = mode })); soon(device)
  end
end

local function target_handler(_, device, command)
  local humidity = math.max(40, math.min(70, command.args.targetHumidity))
  if write(device, HUM, P_TARGET, humidity) then
    device:emit_event(cap.target.targetHumidity({ value = humidity, unit = "%" }))
  end
end

-- Factory for the three on/off switches (buzzer, indicator light, overwet protect).
local function toggle_handler(siid, piid, capability, attr, arg)
  return function(_, device, command)
    local value = command.args[arg]
    if write(device, siid, piid, value == "on") then
      device:emit_event(capability[attr]({ value = value }))
    end
  end
end

local function refresh_handler(_, device) pcall(poll, device) end

-- Move an already-paired device onto this profile version if needed.
local function ensure_profile(device)
  if not device:supports_capability_by_id(cap.mode.ID, "main") then
    device:try_update_metadata({ profile = PROFILE })
  end
end

local function device_added(_, device)
  ensure_profile(device)
  device:emit_event(capabilities.switch.switch.off())
  device:emit_event(capabilities.temperatureMeasurement.temperature({ value = 0, unit = "C" }))
  device:emit_event(capabilities.relativeHumidityMeasurement.humidity(0))
  device:emit_event(cap.mode.mode({ value = "none" }))
  device:emit_event(cap.fan.fanLevel({ value = "level1" }))
  device:emit_event(cap.target.targetHumidity({ value = 40, unit = "%" }))
  device:emit_event(cap.buzzer.buzzer({ value = "off" }))
  device:emit_event(cap.light.indicatorLight({ value = "off" }))
  device:emit_event(cap.overwet.overwetProtect({ value = "off" }))
  device:emit_event(cap.fault.fault({ value = "noFaults" }))
  device:emit_event(cap.status.status({ value = "idle" }))
  device:emit_event(cap.tank.tankFilled({ value = "off" }))
  device:emit_event(cap.low.lowWater({ value = "off" }))
end

local function device_init(_, device)
  ensure_profile(device)
  device:online()
  if config(device) then
    start_polling(device)
    pcall(poll, device)
  end
end

local function device_removed(_, device)
  stop_polling(device)
end

local function device_info_changed(driver, device, _, args)
  local old = args.old_st_store and args.old_st_store.preferences
  if not old then return end
  local new = device.preferences

  if old.createDev == false and new.createDev == true then
    discovery.create_device(driver)
  end

  if old.ipAddress ~= new.ipAddress or old.token ~= new.token or old.pollingInterval ~= new.pollingInterval then
    stop_polling(device)
    if config(device) then
      start_polling(device)
      pcall(poll, device)
    end
  end
end

local driver = Driver("miot-deerma-humidifier-jsq2w", {
  discovery = discovery.handle_discovery,
  lifecycle_handlers = {
    added = device_added,
    init = device_init,
    removed = device_removed,
    infoChanged = device_info_changed,
  },
  capability_handlers = {
    [capabilities.switch.ID] = {
      [capabilities.switch.commands.on.NAME] = on_handler,
      [capabilities.switch.commands.off.NAME] = off_handler,
    },
    [cap.fan.ID] = { [cap.fan.commands.setFanLevel.NAME] = fan_handler },
    [cap.mode.ID] = { [cap.mode.commands.setMode.NAME] = mode_handler },
    [cap.target.ID] = { [cap.target.commands.setTargetHumidity.NAME] = target_handler },
    [cap.buzzer.ID] = { [cap.buzzer.commands.setBuzzer.NAME] = toggle_handler(ALARM, P_BUZZER, cap.buzzer, "buzzer", "buzzer") },
    [cap.light.ID] = { [cap.light.commands.setIndicatorLight.NAME] = toggle_handler(LIGHT, P_LIGHT, cap.light, "indicatorLight", "indicatorLight") },
    [cap.overwet.ID] = { [cap.overwet.commands.setOverwetProtect.NAME] = toggle_handler(CUSTOM, P_OVERWET, cap.overwet, "overwetProtect", "overwetProtect") },
    [capabilities.refresh.ID] = { [capabilities.refresh.commands.refresh.NAME] = refresh_handler },
  },
})

driver:run()
