
-- Fallen - Distance Alert and Visual Indicator Addon

addon.name      = 'Fallen'
addon.author    = 'Seekey'
addon.version   = '1.0'
addon.desc      = 'Track your alt with distance alerts and expanding circle overlay'
addon.link      = 'https://github.com/seekey13/Fallen'

require('common')
local chat = require('chat')
local imgui = require('imgui')
local settings = require('settings')

local MAX_ENTITY_INDEX = 2302
local MIN_ALERT_DISTANCE = 5
local MAX_ALERT_DISTANCE = 30
local DISTANCE_CHECK_INTERVAL = 10  -- Check distance every N frames (~6 times per second at 60 FPS)
local ENTITY_SCAN_INTERVAL = 30     -- Full entity scan every N frames when cache misses

-- Default settings
local default_settings = T{
    target_name = '';
    alert_distance = 15;
    show_gui = false;
    show_circle = false;
    circle_max_size = 20;
    circle_text_size = 1.0;
    circle_x = 200;
    circle_y = 200;
    play_alert_sound = true;
    selected_sound = 'ive-fallen-and-i-cant-get-up.wav';
    show_chat_alert = true;
    chat_alert_message = '%s has fallen and can\'t get up!';
}

local config_data = settings.load(default_settings)

settings.register('settings', 'settings_update', function(s)
    if s ~= nil then
        config_data = s
    end
end)

local config = {}

function config.get(key)
    return config_data[key]
end

function config.set(key, value)
    config_data[key] = value
    settings.save()
end

function config.toggle(key)
    if type(config_data[key]) == 'boolean' then
        config_data[key] = not config_data[key]
        settings.save()
        return config_data[key]
    end
    return nil
end

local alert_triggered = false

local cached_entity_index = nil
local cached_entity_name = ''

local available_sounds = {}
local sound_names = {}

local distance_check_frame_counter = 0
local entity_scan_frame_counter = 0

-- Scan sounds folder for available .wav files
local function scan_sound_files()
    available_sounds = {}
    sound_names = {}
    
    local sounds_path = string.format('%s\\sounds', addon.path)
    local files = ashita.fs.get_dir(sounds_path, '.*\\.wav', false)
    
    if files then
        for _, file in ipairs(files) do
            local filename = file:match('([^\\]+)$')
            if filename then
                table.insert(available_sounds, filename)
                table.insert(sound_names, filename:gsub('\\.wav$', ''))
            end
        end
    end

    table.sort(available_sounds)
    table.sort(sound_names)
end

local function play_sound_file(filename)
    local sound_path = string.format('%s\\sounds\\%s', addon.path, filename)
    ashita.misc.play_sound(sound_path)
end

local function get_entity_by_name(name)
    if not name or name == '' then
        cached_entity_index = nil
        cached_entity_name = ''
        return nil
    end
    
    if name ~= cached_entity_name then
        cached_entity_index = nil
        cached_entity_name = name
        entity_scan_frame_counter = 0
    end

    if cached_entity_index then
        local entity = GetEntity(cached_entity_index)
        if entity and entity.Name == name then
            return entity
        else
            cached_entity_index = nil
        end
    end

    entity_scan_frame_counter = entity_scan_frame_counter + 1
    if entity_scan_frame_counter < ENTITY_SCAN_INTERVAL then
        return nil
    end
    entity_scan_frame_counter = 0

    for i = 0, MAX_ENTITY_INDEX do
        local entity = GetEntity(i)
        if entity and entity.Name == name then
            cached_entity_index = i
            return entity
        end
    end

    cached_entity_index = nil
    return nil
end

local function calculate_distance(entity1, entity2)
    if not entity1 or not entity1.Movement or not entity1.Movement.LocalPosition then
        return nil
    end
    if not entity2 or not entity2.Movement or not entity2.Movement.LocalPosition then
        return nil
    end
    local dx = entity1.Movement.LocalPosition.X - entity2.Movement.LocalPosition.X
    local dy = entity1.Movement.LocalPosition.Y - entity2.Movement.LocalPosition.Y
    local dz = entity1.Movement.LocalPosition.Z - entity2.Movement.LocalPosition.Z
    return math.sqrt(dx * dx + dy * dy + dz * dz)
end

local function get_distance_to_entity(name)
    local player = GetPlayerEntity()
    if not player then return nil, "Unable to get player entity" end

    local target = get_entity_by_name(name)
    if not target then return nil, string.format("%s not found", name) end

    local distance = calculate_distance(player, target)
    if not distance then return nil, "Unable to calculate distance" end

    return distance, nil
end

local function render_gui()
    if not config.get('show_gui') then
        return
    end
    
    local is_open = {true}
    if imgui.Begin('Fallen', is_open, ImGuiWindowFlags_AlwaysAutoResize) then
        local target_name = config.get('target_name')
        if target_name ~= '' then
            local distance, error_msg = get_distance_to_entity(target_name)
            if error_msg then
                imgui.TextColored({1.0, 0.4, 0.4, 1.0}, error_msg)
            elseif distance then
                local threshold = config.get('alert_distance')
                if distance > threshold then
                    imgui.TextColored({1.0, 0.4, 0.4, 1.0}, string.format('%.1f yalms', distance))
                else
                    imgui.TextColored({0.4, 1.0, 0.4, 1.0}, string.format('%.1f yalms', distance))
                end
            end
        else
            imgui.Text('No target set')
        end
        
        imgui.Spacing()
        imgui.Separator()
        imgui.Spacing()
        
        imgui.Text('Player Name')
        imgui.SameLine()
        imgui.SetCursorPosX(170)
        imgui.Text('Alert Distance')

        local name_buffer = {config.get('target_name')}
        imgui.PushItemWidth(150)
        if imgui.InputText('##targetname', name_buffer, 32) then
            config.set('target_name', name_buffer[1])
            alert_triggered = false  -- Reset alert when name changes
        end
        imgui.PopItemWidth()
        
        imgui.SameLine()
        local distance_buffer = {config.get('alert_distance')}
        imgui.PushItemWidth(150)
        if imgui.SliderInt('##alertdistance', distance_buffer, MIN_ALERT_DISTANCE, MAX_ALERT_DISTANCE) then
            config.set('alert_distance', distance_buffer[1])
            alert_triggered = false  -- Reset alert when distance changes
        end
        imgui.PopItemWidth()
        
        imgui.Spacing()
        imgui.Separator()
        imgui.Spacing()
        
        local show_circle = config.get('show_circle')
        local show_circle_buffer = {show_circle}
        if imgui.Checkbox('Circle Overlay', show_circle_buffer) then
            config.set('show_circle', show_circle_buffer[1])
        end
        
        if show_circle then
            imgui.Text('Size')
            imgui.SameLine()
            imgui.SetCursorPosX(170)
            imgui.Text('Text')

            local size_buffer = {config.get('circle_max_size')}
            imgui.PushItemWidth(150)
            if imgui.SliderInt('##circlesize', size_buffer, 10, 50) then
                config.set('circle_max_size', size_buffer[1])
            end
            imgui.PopItemWidth()
            
            imgui.SameLine()
            local text_size_buffer = {config.get('circle_text_size')}
            imgui.PushItemWidth(150)
            if imgui.SliderFloat('##textsize', text_size_buffer, 0.5, 2.0, '%.1f') then
                config.set('circle_text_size', text_size_buffer[1])
            end
            imgui.PopItemWidth()
            
            imgui.Spacing()
        end
        
        imgui.Spacing()
        imgui.Separator()
        imgui.Spacing()
        
        local play_sound = config.get('play_alert_sound')
        local play_sound_buffer = {play_sound}
        if imgui.Checkbox('Sound Alert', play_sound_buffer) then
            config.set('play_alert_sound', play_sound_buffer[1])
        end
        
        if play_sound then
            if #available_sounds > 0 then
                local selected_sound = config.get('selected_sound')
                local current_idx = 0
                for i, sound in ipairs(available_sounds) do
                    if sound == selected_sound then
                        current_idx = i - 1
                        break
                    end
                end

                local idx_buffer = {current_idx}
                imgui.PushItemWidth(310)
                if imgui.Combo('##soundselect', idx_buffer, sound_names, #sound_names) then
                    local new_sound = available_sounds[idx_buffer[1] + 1]
                    config.set('selected_sound', new_sound)
                    play_sound_file(new_sound)
                end
                imgui.PopItemWidth()
            else
                imgui.TextColored({1.0, 0.4, 0.4, 1.0}, 'No .wav files found in sounds folder')
            end
        end
        
        imgui.Spacing()
        imgui.Separator()
        imgui.Spacing()
        
        local show_chat = config.get('show_chat_alert')
        local show_chat_buffer = {show_chat}
        if imgui.Checkbox('Chat Alert', show_chat_buffer) then
            config.set('show_chat_alert', show_chat_buffer[1])
        end
        
        if show_chat then
            imgui.Text('Message (%%s = Player Name)')
            local message_buffer = {config.get('chat_alert_message')}
            imgui.PushItemWidth(310)
            if imgui.InputText('##chatmessage', message_buffer, 256) then
                config.set('chat_alert_message', message_buffer[1])
            end
            imgui.PopItemWidth()
        end
        
        imgui.End()
    end

    if not is_open[1] then
        config.set('show_gui', false)
    end
end

local function render_circle()
    if not config.get('show_circle') then
        return
    end
    
    local target_name = config.get('target_name')
    if target_name == '' then
        return
    end
    
    local player = GetPlayerEntity()
    if not player then return end

    local target = get_entity_by_name(target_name)
    if not target then return end

    local distance = calculate_distance(player, target)
    if not distance then return end

    local windowW = 200
    local windowH = 200
    
    imgui.SetNextWindowPos({ config.get('circle_x'), config.get('circle_y') }, ImGuiCond_FirstUseEver)
    imgui.SetNextWindowSize({ windowW, windowH })
    imgui.SetNextWindowSizeConstraints({ windowW, windowH }, { windowW, windowH })
    
    local windowFlags = bit.bor(
        ImGuiWindowFlags_NoDecoration,
        ImGuiWindowFlags_NoResize,
        ImGuiWindowFlags_NoBackground,
        ImGuiWindowFlags_NoBringToFrontOnFocus,
        ImGuiWindowFlags_NoFocusOnAppearing
    )
    
    if imgui.Begin('Fallencircle', true, windowFlags) then
        local posX, posY = imgui.GetCursorScreenPos()
        local centerX = windowW / 2 + posX
        local centerY = windowH / 2 + posY
        
        local threshold = config.get('alert_distance')
        local min_radius = 1
        local max_radius = config.get('circle_max_size')

        local radius
        if distance >= threshold then
            radius = max_radius
        else
            radius = min_radius + (distance / threshold) * (max_radius - min_radius)
        end

        local circle_color
        if distance < threshold then
            circle_color = { 0.4, 1.0, 0.4, 0.6 }
        else
            circle_color = { 1.0, 0.4, 0.4, 0.6 }
        end

        imgui.GetWindowDrawList():AddCircleFilled(
            { centerX, centerY },
            radius,
            imgui.GetColorU32(circle_color),
            32
        )
        
        if distance >= threshold then
            local distance_text = string.format('%.1f', distance)
            local text_scale = config.get('circle_text_size')
            local text_width = 40 * text_scale
            local text_height = 15 * text_scale
            imgui.SetCursorScreenPos({ centerX - text_width / 2 + 2, centerY - text_height / 2 })
            imgui.SetWindowFontScale(text_scale)
            imgui.TextColored({ 1.0, 1.0, 1.0, 1.0 }, distance_text)
            imgui.SetWindowFontScale(1.0)
        end
        
        imgui.End()
    end
end

local function monitor_distance()
    distance_check_frame_counter = distance_check_frame_counter + 1
    if distance_check_frame_counter < DISTANCE_CHECK_INTERVAL then
        return
    end
    distance_check_frame_counter = 0
    
    local target_name = config.get('target_name')
    if target_name == '' then
        alert_triggered = false
        return
    end

    local distance, error_msg = get_distance_to_entity(target_name)
    if error_msg then
        alert_triggered = false
        return
    end

    local threshold = config.get('alert_distance')
    if distance > threshold then
        if not alert_triggered then
            if config.get('play_alert_sound') then
                play_sound_file(config.get('selected_sound'))
            end
            alert_triggered = true
            if config.get('show_chat_alert') then
                local message = config.get('chat_alert_message')
                print(chat.header(addon.name):append(chat.error(
                    string.format(message, target_name)
                )))
            end
        end
    else
        alert_triggered = false
    end
end

ashita.events.register('command', 'command_cb', function (e)
    local args = e.command:args()
    if #args == 0 or args[1]:lower() ~= '/fallen' then
        return
    end
    e.blocked = true
    local new_state = config.toggle('show_gui')
    if new_state then
        print(chat.header(addon.name):append(chat.message('Configuration panel opened')))
    else
        print(chat.header(addon.name):append(chat.message('Configuration panel closed')))
    end
end)

ashita.events.register('load', 'load_cb', function ()
    scan_sound_files()
    print(chat.header(addon.name):append(chat.message('Loaded! Use /fallen to configure')))
end)

ashita.events.register('unload', 'unload_cb', function ()
    print(chat.header(addon.name):append(chat.message('Unloaded.')))
end)

ashita.events.register('d3d_present', 'present_cb', function ()
    render_gui()
    render_circle()
    monitor_distance()
end)
