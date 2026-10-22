-- 现在UI界面大部分都是改自smod
TEO = TEO_get_mod()
if TEO then
    TEO.GUI = TEO.GUI or {}
    TEO.GUI.DynamicUIManager = TEO.GUI.DynamicUIManager or {}
    TEO.LAST_VIEWED_MODS_PAGE = TEO.LAST_VIEWED_MODS_PAGE or nil
end

local function TEO_get_dynamic_ui_manager()
    if SMODS and SMODS.GUI and SMODS.GUI.DynamicUIManager then
        return SMODS.GUI.DynamicUIManager
    end
    return TEO.GUI.DynamicUIManager
end

local function TEO_generate_base_node(staticPageDefinition)
    return {
        n = G.UIT.ROOT,
        config = {
            emboss = 0.05,
            minh = 6,
            r = 0.1,
            minw = 8,
            align = "cm",
            colour = G.C.BLACK
        },
        nodes = {
            staticPageDefinition
        }
    }
end

local function TEO_call_dynamic_init_tab(dynamic_manager, args)
    if not dynamic_manager or type(dynamic_manager.initTab) ~= "function" then
        return nil
    end

    local ok, result = pcall(dynamic_manager.initTab, args)
    if ok and type(result) == "table" then
        return result
    end

    ok, result = pcall(dynamic_manager.initTab, dynamic_manager, args)
    if ok and type(result) == "table" then
        return result
    end

    return nil
end

local function TEO_call_dynamic_update(dynamic_manager, ui_definitions)
    if not dynamic_manager or type(dynamic_manager.updateDynamicAreas) ~= "function" then
        TEO.GUI.DynamicUIManager.updateDynamicAreas(ui_definitions)
        return
    end

    local ok = pcall(dynamic_manager.updateDynamicAreas, ui_definitions)
    if ok then return end

    pcall(dynamic_manager.updateDynamicAreas, dynamic_manager, ui_definitions)
end

-- TEO 独立动态 UI 管理器（避免复用 SMODS 的全局管理器状态）
function TEO.GUI.DynamicUIManager.initTab(args)
    local updateFunctions = args.updateFunctions or {}
    local staticPageDefinition = args.staticPageDefinition

    for _, updateFunction in pairs(updateFunctions) do
        G.E_MANAGER:add_event(Event({
            func = function()
                updateFunction({ cycle_config = {} })
                return true
            end
        }))
    end

    -- SMODS 版本兼容：旧版是全局 generateBaseNode，新版可能不存在该全局
    if type(generateBaseNode) == "function" then
        return generateBaseNode(staticPageDefinition)
    end
    if SMODS and SMODS.GUI and type(SMODS.GUI.generateBaseNode) == "function" then
        return SMODS.GUI.generateBaseNode(staticPageDefinition)
    end
    return TEO_generate_base_node(staticPageDefinition)
end

function TEO.GUI.DynamicUIManager.updateDynamicAreas(uiDefinitions)
    for id, uiDefinition in pairs(uiDefinitions or {}) do
        local dynamicArea = G.OVERLAY_MENU and G.OVERLAY_MENU:get_UIE_by_ID(id)
        if dynamicArea and dynamicArea.config and dynamicArea.config.object then
            dynamicArea.config.object:remove()
            dynamicArea.config.object = UIBox({
                definition = uiDefinition,
                config = { offset = { x = 0, y = 0.5 }, align = 'cm', parent = dynamicArea }
            })
        end
    end
end

local function TEO_patch_backspace_repeat()
    if not TEO then return end
    if TEO._backspace_repeat_patch_applied then return end
    if not Controller or type(Controller) ~= "table" then return end

    local original_key_hold_update = Controller.key_hold_update
    local original_key_release_update = Controller.key_release_update

    if type(original_key_hold_update) ~= "function" or type(original_key_release_update) ~= "function" then
        return
    end

    local INITIAL_DELAY = 0.35
    local REPEAT_INTERVAL = 0.045

    local function reset_repeat_state(controller)
        if controller then
            controller._teo_backspace_repeat_state = nil
        end
    end

    Controller.key_hold_update = function(self, key, dt)
        original_key_hold_update(self, key, dt)

        if key ~= "backspace" then return end
        if not self or not self.text_input_hook then
            reset_repeat_state(self)
            return
        end

        if ((self.locked) and not G.SETTINGS.paused) or (self.locks.frame) or (self.frame_buttonpress) then return end

        local state = self._teo_backspace_repeat_state
        if not state then
            state = { hold_time = 0, repeat_acc = 0 }
            self._teo_backspace_repeat_state = state
        end

        local step = dt or 0
        if step <= 0 then return end

        state.hold_time = state.hold_time + step
        if state.hold_time < INITIAL_DELAY then return end

        state.repeat_acc = state.repeat_acc + step
        while state.repeat_acc >= REPEAT_INTERVAL do
            state.repeat_acc = state.repeat_acc - REPEAT_INTERVAL
            if not self.text_input_hook then
                reset_repeat_state(self)
                return
            end
            G.FUNCS.text_input_key({
                key = "backspace",
                caps = self.held_keys and (self.held_keys["lshift"] or self.held_keys["rshift"])
            })
        end
    end

    Controller.key_release_update = function(self, key, dt)
        if key == "backspace" then
            reset_repeat_state(self)
        end
        return original_key_release_update(self, key, dt)
    end

    TEO._backspace_repeat_patch_applied = true
end

TEO_patch_backspace_repeat()

local function TEO_is_ai_config_input(hook_config)
    local input_id = hook_config and hook_config.id
    return input_id == "teo_cfg_url_input" or
        input_id == "teo_cfg_model_input" or
        input_id == "teo_cfg_key_input" or
        input_id == "teo_cfg_glossary_input" or
        input_id == "teo_test_text_input"
end

local TEO_API_INPUT_FIELDS = {
    api_url = true,
    api_model = true,
    api_key = true,
    api_glossary = true
}

local function TEO_get_active_api_input_field()
    local target_field = nil

    if G and G.CONTROLLER and G.CONTROLLER.text_input_hook and
        G.CONTROLLER.text_input_hook.config and
        G.CONTROLLER.text_input_hook.config.ref_table and
        G.CONTROLLER.text_input_hook.config.ref_table.ref_value then
        target_field = G.CONTROLLER.text_input_hook.config.ref_table.ref_value
    end

    if not TEO_API_INPUT_FIELDS[target_field] then
        target_field = nil
    end

    if not target_field and G and G.CONTROLLER and G.CONTROLLER.text_input_id then
        local id = G.CONTROLLER.text_input_id
        if id == "teo_cfg_url_input" then
            target_field = "api_url"
        elseif id == "teo_cfg_model_input" then
            target_field = "api_model"
        elseif id == "teo_cfg_key_input" then
            target_field = "api_key"
        elseif id == "teo_cfg_glossary_input" then
            target_field = "api_glossary"
        end
    end

    if TEO_API_INPUT_FIELDS[target_field] then
        return target_field
    end

    return "api_key"
end

local function TEO_set_mobile_text_input(enabled)
    if not (love and love.keyboard and type(love.keyboard.setTextInput) == "function") then return end
    enabled = not not enabled

    if TEO._mobile_text_input_enabled == enabled then return end
    if enabled and not (G and G.CONTROLLER and G.CONTROLLER.HID and G.CONTROLLER.HID.touch) then return end

    TEO._mobile_text_input_enabled = enabled
    pcall(love.keyboard.setTextInput, enabled)
end

local function TEO_resolve_ai_input_char(args, hook_config)
    if not args or type(args.key) ~= "string" or string.len(args.key) ~= 1 then return nil end
    if not hook_config or not hook_config.extended_corpus then return nil end

    local key = args.key
    local use_caps = args.caps or (G and G.CONTROLLER and G.CONTROLLER.capslock) or hook_config.all_caps

    if use_caps then
        local lower_ext = [[1234567890-=;',./[]\`]]
        local upper_ext = [[!@#$%^&*()_+:"<>?{}|~]]
        local shifted_index = string.find(lower_ext, key, 1, true)
        if shifted_index then
            key = string.sub(upper_ext, shifted_index, shifted_index)
        else
            key = string.upper(key)
        end
    end

    local corpus = '123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz' .. [[ 0!@#$%^&*()_+-={}[]|\:;"'<>,.?/`~]]
    if string.find(corpus, key, 1, true) then
        return key
    end
    return nil
end

local function TEO_try_insert_ai_char(character, hook_config)
    if type(character) ~= "string" or string.len(character) ~= 1 then return false end
    if not hook_config or not hook_config.text or not hook_config.text.ref_table then return false end

    local text = hook_config.text
    local current_text = text.ref_table[text.ref_value] or ""
    local max_length = hook_config.max_length or 0
    if string.len(current_text) >= max_length then return false end

    TRANSPOSE_TEXT_INPUT(0)
    MODIFY_TEXT_INPUT({
        letter = character,
        text_table = text,
        pos = text.current_position + 1
    })
    TRANSPOSE_TEXT_INPUT(1)
    return true
end

local function TEO_paste_to_ai_input()
    local clipboard = (G and G.F_LOCAL_CLIPBOARD and G.CLIPBOARD) or
        (love and love.system and love.system.getClipboardText and love.system.getClipboardText()) or ""
    if clipboard == "" then return end

    for i = 1, string.len(clipboard) do
        local ch = string.sub(clipboard, i, i)
        if ch ~= "\r" and ch ~= "\n" then
            local hook_now = G and G.CONTROLLER and G.CONTROLLER.text_input_hook
            local cfg_now = hook_now and hook_now.config and hook_now.config.ref_table
            if not (hook_now and cfg_now and TEO_is_ai_config_input(cfg_now)) then
                return
            end

            local mapped = TEO_resolve_ai_input_char({ key = ch, caps = false }, cfg_now)
            TEO_try_insert_ai_char(mapped, cfg_now)
        end
    end
end

local function TEO_patch_ai_input_special_chars()
    if not TEO then return end
    if TEO._ai_input_special_patch_applied then return end
    if not G or not G.FUNCS or type(G.FUNCS.text_input_key) ~= "function" then return end

    local original_text_input_key = G.FUNCS.text_input_key
    G.FUNCS.text_input_key = function(args)
        local hook = G and G.CONTROLLER and G.CONTROLLER.text_input_hook
        local hook_config = hook and hook.config and hook.config.ref_table

        if hook and hook_config and TEO_is_ai_config_input(hook_config) then
            args = args or {}

            local held_keys = G and G.CONTROLLER and G.CONTROLLER.held_keys
            local ctrl_down = held_keys and (held_keys["lctrl"] or held_keys["rctrl"])
            if ctrl_down and (args.key == "v" or args.key == "V") then
                TEO_paste_to_ai_input()
                return
            end

            local mapped = TEO_resolve_ai_input_char(args, hook_config)
            if mapped then
                TEO_try_insert_ai_char(mapped, hook_config)
                return
            end

            local result = original_text_input_key(args)
            if not (G and G.CONTROLLER and G.CONTROLLER.text_input_hook) then
                TEO_set_mobile_text_input(false)
            end
            return result
        end

        local result = original_text_input_key(args)
        if not (G and G.CONTROLLER and G.CONTROLLER.text_input_hook) then
            TEO_set_mobile_text_input(false)
        end
        return result
    end

    TEO._ai_input_special_patch_applied = true
end

TEO_patch_ai_input_special_chars()

local function TEO_patch_mobile_text_input()
    if TEO._mobile_text_input_patch_applied then return end
    if not G or not G.FUNCS or type(G.FUNCS.select_text_input) ~= "function" then return end

    local original_select_text_input = G.FUNCS.select_text_input
    G.FUNCS.select_text_input = function(e)
        original_select_text_input(e)
        if G and G.CONTROLLER and G.CONTROLLER.HID and G.CONTROLLER.HID.touch then
            TEO_set_mobile_text_input(true)
        end
    end

    local original_textinput = love and love.textinput
    love.textinput = function(text)
        if G and G.CONTROLLER and G.CONTROLLER.HID and G.CONTROLLER.HID.touch and
            G.CONTROLLER.text_input_hook and type(text) == "string" and text ~= "" then
            if utf8 and type(utf8.codes) == "function" and type(utf8.char) == "function" then
                for _, code in utf8.codes(text) do
                    G.FUNCS.text_input_key({ key = utf8.char(code) })
                end
            else
                for i = 1, #text do
                    G.FUNCS.text_input_key({ key = text:sub(i, i) })
                end
            end
            return
        end

        if original_textinput then
            return original_textinput(text)
        end
    end

    TEO._mobile_text_input_patch_applied = true
end

TEO_patch_mobile_text_input()


TEO_MODS_SEARCH = TEO_MODS_SEARCH or { query = "", applied = "" }

local recalculateModsList

function G.FUNCS.update_teo_mod_list(args)
    if not args or not args.cycle_config then return end
    local dynamic_manager = TEO_get_dynamic_ui_manager()
    TEO_call_dynamic_update(dynamic_manager, {
        ["teo_mods_list"] = TEO.GUI.dynamicModListContent(args.cycle_config.current_option)
    })
end

function G.FUNCS.update_teo_mods_pager(args)
    local currentPage, pageOptions, showingList = recalculateModsList()
    local nodes = {}
    if showingList and #pageOptions > 1 and SMODS and SMODS.GUI and SMODS.GUI.createOptionSelector then
        nodes[1] = SMODS.GUI.createOptionSelector({
            label = "",
            scale = 0.8,
            options = pageOptions,
            opt_callback = 'update_teo_mod_list',
            no_pips = true,
            current_option = currentPage,
        })
    end
    TEO_call_dynamic_update(TEO_get_dynamic_ui_manager(), {
        ["teo_mods_pager"] = {
            n = G.UIT.R,
            config = { align = "cm", padding = 0.05 },
            nodes = nodes
        }
    })
end

local function TEO_refresh_mods_list()
    if not (G and G.OVERLAY_MENU) then return end
    local area = G.OVERLAY_MENU.get_UIE_by_ID and G.OVERLAY_MENU:get_UIE_by_ID('teo_mods_list')
    if not area then return end
    TEO.LAST_VIEWED_MODS_PAGE = 1
    TEO_call_dynamic_update(TEO_get_dynamic_ui_manager(), {
        ["teo_mods_list"] = TEO.GUI.dynamicModListContent(1)
    })
    if G.FUNCS.update_teo_mods_pager then
        G.FUNCS.update_teo_mods_pager({})
    end
end

local function TEO_mods_search_poll()
    if (TEO_MODS_SEARCH.query or "") == (TEO_MODS_SEARCH.applied or "") then return end
    TEO_MODS_SEARCH.applied = TEO_MODS_SEARCH.query or ""
    TEO_refresh_mods_list()
end

if Game and Game.update and not TEO._mods_search_hooked then
    TEO._mods_search_hooked = true
    local original_game_update = Game.update
    Game.update = function(self, dt)
        local result = original_game_update(self, dt)
        if (TEO_MODS_SEARCH.query or "") ~= (TEO_MODS_SEARCH.applied or "") then
            local ok, err = pcall(TEO_mods_search_poll)
            if not ok then
                TEO_MODS_SEARCH.applied = TEO_MODS_SEARCH.query or ""
                if TEO_dbg_print then
                    TEO_dbg_print('[TEOcean] mods search refresh failed:', tostring(err))
                end
            end
        end
        return result
    end
end

function G.FUNCS.openAdaptedModsDirectory(options)
    love.system.openURL(TEO.path .. 'impl/mods/')
end

local function createTextColNode(text, scale, colour, node)
    return {
        n = node or G.UIT.R,
        config = { padding = 0, align = "lc", maxw = 2.8, maxh = 1.5, },
        nodes = {
            { n = G.UIT.T, config = { text = text, colour = colour or G.C.UI.TEXT_LIGHT, scale = scale * 0.7 } },
        }
    }
end

local function TEO_mods_match_query(modInfo)
    local query = (TEO_MODS_SEARCH.query or ""):lower()
    if query == "" then return true end
    local name = tostring(modInfo.name or ""):lower()
    local id = tostring(modInfo.id or ""):lower()
    return name:find(query, 1, true) ~= nil or id:find(query, 1, true) ~= nil
end

-- 获取已适配并已安装的Mod列表
local function get_adapted_mods_list()
    local adapted_mods = {}
    for _, modInfo in ipairs(SMODS.mod_list or {}) do
        if (modInfo and modInfo.id and modInfo.path) then
            -- 检查是否在 impl/mods/<modid>/ 下存在对应文件夹
            local impl_mod_dir = TEO.path .. 'impl/mods/' .. modInfo.id .. '/'
            if NFS.getInfo(impl_mod_dir) and TEO_mods_match_query(modInfo) then
                table.insert(adapted_mods, modInfo)
            end
        end
    end
    return adapted_mods
end


function recalculateModsList(page)
    if (TEO_MODS_SEARCH.query or "") ~= "" then
        page = 1
    end
    page = page or TEO.LAST_VIEWED_MODS_PAGE or 1
    TEO.LAST_VIEWED_MODS_PAGE = page
    local adapted_mods = get_adapted_mods_list()
    local modsRowPerPage = 2
    local modsColPerRow = 3
    local startIndex = (page - 1) * modsRowPerPage * modsColPerRow + 1
    local endIndex = startIndex + modsRowPerPage * modsColPerRow - 1
    local totalPages = math.max(1, math.ceil(#adapted_mods / (modsRowPerPage * modsColPerRow)))
    local currentPage = localize('k_page') .. ' ' .. page .. "/" .. totalPages
    local pageOptions = {}
    for i = 1, totalPages do
        table.insert(pageOptions, (localize('k_page') .. ' ' .. tostring(i) .. "/" .. totalPages))
    end
    local showingList = #adapted_mods > 0

    return currentPage, pageOptions, showingList, startIndex, endIndex, modsRowPerPage, modsColPerRow, adapted_mods
end

local function concatAuthors(authors)
    if type(authors) == "table" then
        return table.concat(authors, ", ")
    end
    return authors or localize('b_unknown')
end

local function createClickableModBox(modInfo, scale)
    local function invert(c)
        return { 1 - c[1], 1 - c[2], 1 - c[3], c[4] }
    end
    TEO_init_UI_configs()
    local mod_state = { should_teo_localize = false }
    if TEO.config and TEO.config.clicked_list and TEO.config.clicked_list[modInfo.id] == true then
        mod_state.should_teo_localize = true
    end
    if TEO.need_reload == nil then
        TEO.need_reload = false
    end

    local col, text_col, bg_col
    if modInfo.can_load then
        col = mix_colours(G.C.UI.TEXT_DARK, { 0.7, 0.8, 0.9, 1 }, 0.8)
    elseif modInfo.disabled then
        col = mix_colours(G.C.UI.BACKGROUND_INACTIVE, { 0, 0, 0, 1 }, 0.6)
    else
        col = G.C.RED
        text_col = G.C.TEXT_DARK
    end
    bg_col = mix_colours({ 0.5, 0.5, 0.5, 0.2 }, col, 0.5)
    local label_nodes = {}
    local modname_split = SMODS.smart_line_splitter(modInfo.name, 18, true)
    for _, v in ipairs(modname_split) do
        table.insert(label_nodes, createTextColNode(v, scale * 1.2, text_col))
    end
    local version_col = copy_table(G.C.WHITE)
    version_col[4] = 0.6
    if modInfo.lovely_only then
        table.insert(label_nodes, createTextColNode(localize('b_lovely_mod'), scale, version_col))
    end
    local sub_node_1 = {}
    local under_checkbox_nodes = {}
    if modInfo.version and modInfo.version ~= '0.0.0' then
        table.insert(sub_node_1, createTextColNode(('%s'):format(modInfo.version), scale, version_col, G.UIT.C))
    end
    if modInfo.config_tab then
        local is_config_func = type(modInfo.config_tab) == "function"
        table.insert(under_checkbox_nodes, {
            n = G.UIT.R,
            config = {
                page = is_config_func and "config",
                padding = 0.1,
                align = "cm",
                colour = is_config_func and G.C.BLUE,
                button = is_config_func and ("openModUI_" .. modInfo.id),
                shadow = is_config_func,
                shadow_height = 0.5,
                r = 0.1,
                hover = is_config_func
            },
            nodes = {
                {
                    n = G.UIT.O,
                    config = {
                        object = SMODS.create_sprite(0, 0, 0.3, 0.3, 'mod_tags', { x = 2, y = 0 })
                    }
                }
            }
        })
    end
    if #sub_node_1 > 0 then
        table.insert(label_nodes, {
            n = G.UIT.R,
            config = {

            },
            nodes = sub_node_1
        })
    end
    if not modInfo.lovely_only then
        local translators = TEO_get_translators(modInfo, TEO_get_cur_language())
        local tx = concatAuthors(translators)
        local the_colour = mix_colours(G.C.BLACK, G.C.WHITE, 0.2)
        the_colour[4] = 0.8
        local authorDynatext = DynaText {
            string = tx,
            scale = scale * 0.7,
            colours = { the_colour },
            shadow = true,
            maxw = 2.4,
            marquee = false,
        }
        table.insert(label_nodes,
            {
                n = G.UIT.R,
                config = { padding = 0, align = "lc", maxw = 4.5, maxh = 1.5, },
                nodes = {
                    { n = G.UIT.T, config = { text = localize('b_t_by'), scale = scale * 0.7, colour = the_colour } },
                    {
                        n = G.UIT.O, config = { object = authorDynatext }
                    }
                }
            })
    end
    if not _RELEASE_MODE and modInfo.priority then
        table.insert(label_nodes,
            createTextColNode(('%s%s'):format(localize('b_priority'), number_format(modInfo.priority)), scale,
                version_col))
    end

    return {
        n = G.UIT.C,
        config = { align = "cm", padding = 0.05 },
        nodes = {
            {
                n = G.UIT.C,
                config = { padding = 0.05, align = "cm", colour = bg_col, r = 0.1, minw = 1.5, minh = 1 },
                nodes = {
                    {
                        n = G.UIT.C,
                        config = {
                            padding = 0.1,
                            align = "lc",
                            page = "mod_desc",
                            button = "openModUI_" .. modInfo.id,
                            minw = 4.25,
                            minh = 1.4,
                            maxh = 1.4,
                            r = 0.1,
                            colour = col,
                            shadow = true,
                            shadow_height = 0.5,
                            hover = true,
                        },
                        nodes = {
                            {
                                n = G.UIT.C,
                                config = { align = "cm" },
                                nodes = {
                                    buildModtag(modInfo),
                                }
                            },
                            {
                                n = G.UIT.C,
                                config = { align = "lc", },
                                nodes = label_nodes
                            },
                        }
                    },
                    {
                        n = G.UIT.C,
                        config = { padding = 0.05, align = "cm" },
                        nodes = {
                            {
                                n = G.UIT.R,
                                config = { align = "cm" },
                                nodes = {
                                    create_toggle({
                                        label = '',
                                        ref_table = mod_state,
                                        ref_value = 'should_teo_localize',
                                        col = true,
                                        hide_label = true,
                                        w = 0,
                                        h = 0.2,
                                        scale = 1,
                                        callback = (
                                            function(_set_toggle)
                                                -- 检查是否启用运行时覆盖模式
                                                local use_runtime = TEO.config and TEO.config.use_runtime_override or
                                                    false
                                                local should_localize = mod_state.should_teo_localize == true

                                                if should_localize then
                                                    -- 勾选：根据模式执行不同操作
                                                    if use_runtime then
                                                        -- 运行时模式：内存中覆盖
                                                        TEO_dbg_print(('[TEOcean Runtime] 为 %s 应用内存覆盖'):format(modInfo
                                                            .id))
                                                        local ok, applied = pcall(TEO_apply_runtime_localization, modInfo.id)
                                                        if ok and applied then
                                                            TEO_dbg_print(('[TEOcean Runtime] %s 内存覆盖完成'):format(modInfo
                                                                .id))
                                                        else
                                                            TEO_dbg_print(('[TEOcean Runtime] %s 内存覆盖失败: %s'):format(
                                                                modInfo.id, tostring(applied)))
                                                        end
                                                    else
                                                        -- 磁盘模式：写入文件
                                                        print(('[TEOcean] 开始为 %s 执行本地化合并'):format(modInfo.id))
                                                        local ok, merged, err = pcall(merge_impl_mod_localizations_for_mod,
                                                            modInfo)
                                                        if ok and merged then
                                                            print(('[TEOcean] %s 本地化合并完成'):format(modInfo.id))
                                                        else
                                                            print(('[TEOcean] %s 本地化合并失败: %s'):format(modInfo.id,
                                                                tostring(err or merged)))
                                                        end
                                                    end
                                                else
                                                    -- 取消勾选：根据模式执行不同操作
                                                    if use_runtime then
                                                        -- 运行时模式：移除内存覆盖
                                                        TEO_dbg_print(('[TEOcean Runtime] 为 %s 移除内存覆盖'):format(modInfo
                                                            .id))
                                                        local ok, removed = pcall(TEO_remove_runtime_localization, modInfo
                                                            .id)
                                                        if ok and removed then
                                                            TEO_dbg_print(('[TEOcean Runtime] %s 内存覆盖已移除'):format(
                                                                modInfo.id))
                                                        else
                                                            TEO_dbg_print(('[TEOcean Runtime] %s 移除失败: %s'):format(
                                                                modInfo.id, tostring(removed)))
                                                        end
                                                    else
                                                        -- 磁盘模式：恢复原始本地化
                                                        print(('[TEOcean] 开始为 %s 恢复原始本地化'):format(modInfo.id))
                                                        local ok, err = pcall(restore_original_localization_for_mod,
                                                            modInfo)
                                                        if ok then
                                                            print(('[TEOcean] %s 本地化恢复完成'):format(modInfo.id))
                                                        else
                                                            print(('[TEOcean] %s 本地化恢复失败: %s'):format(modInfo.id,
                                                                tostring(err)))
                                                        end
                                                    end
                                                end

                                                -- 保存配置
                                                TEO.config = TEO.config or {}
                                                TEO.config.clicked_list = TEO.config.clicked_list or {}
                                                TEO.config.clicked_list[modInfo.id] = should_localize
                                                TEO_save_configs()
                                            end)
                                    })
                                }
                            },
                            unpack(under_checkbox_nodes)
                        }
                    }
                }
            }
        }
    }
end

function TEO.GUI.dynamicModListContent(page)
    local scale = 0.75
    local _, __, showingList, startIndex, endIndex, modsRowPerPage, modsColPerRow, adapted_mods = recalculateModsList(
        page)

    local modNodes = {}

    -- If no mods are loaded, show a default message
    if showingList == false then
        local query = TEO_MODS_SEARCH.query or ""
        if query ~= "" then
            modNodes[#modNodes + 1] = TEO_UI.empty({
                glyph = '?',
                title = TEO_UI.L('teo_mods_search_empty', '没有匹配的模组'),
                lines = {
                    (TEO_UI.L('teo_mods_search_empty_hint', '没有找到包含「%s」的模组')):format(query),
                    TEO_UI.L('teo_mods_search_empty_hint2', '删掉搜索词即可看全部'),
                },
                padding = 0.4,
            })
        else
            modNodes[#modNodes + 1] = TEO_UI.empty({
                glyph = '+',
                title = TEO_UI.L('teo_mods_empty_title', '还没有适配的模组'),
                lines = {
                    TEO_UI.L('teo_mods_empty_hint1', '把汉化文件放进 impl/mods/<模组ID>/'),
                    TEO_UI.L('teo_mods_empty_hint2', '重新打开这个页面就能识别到'),
                },
                action = {
                    label = TEO_UI.L('teo_open_mods_dir', '打开目录'),
                    button = 'openAdaptedModsDirectory',
                },
                padding = 0.4,
            })
        end
    else
        local modCount = 0
        local id = 0
        local current_row = {}

        for _, condition in ipairs({
            function(m) return not m.can_load and not m.disabled end,
            function(m) return m.can_load and m.config_tab end,
            function(m) return m.can_load and not m.config_tab end,
            function(m) return m.disabled end,
        }) do
            for _, modInfo in ipairs(adapted_mods) do
                if modCount >= modsRowPerPage * modsColPerRow then break end
                if condition(modInfo) then
                    id = id + 1
                    if id >= startIndex and id <= endIndex then
                        table.insert(current_row, createClickableModBox(modInfo, scale * 0.5))
                        modCount = modCount + 1
                        if math.fmod(modCount, modsColPerRow) == 0 then
                            table.insert(modNodes, {
                                n = G.UIT.R,
                                config = { padding = 0, align = "lc" },
                                nodes = current_row
                            })
                            current_row = {}
                        end
                    end
                end
            end
        end
        if #current_row > 0 then
            table.insert(modNodes, {
                n = G.UIT.R,
                config = { padding = 0, align = "lc" },
                nodes = current_row
            })
        end
    end

    return {
        n = G.UIT.C,
        config = {
            r = 0.1,
            align = "cm",
            padding = 0,
        },
        nodes = modNodes
    }
end

-- copy from smods GUI
function TEO.GUI.staticModListContent()
    local scale = 0.75
    recalculateModsList()
    return {
        n = G.UIT.R,
        config = {
            minh = 8.5,
            r = 0.1,
            minw = 17,
            align = "cm",
            padding = 0.05,
            colour = G.C.BLACK
        },
        nodes = {
            -- row container
            {
                n = G.UIT.C,
                config = { align = "cm", padding = 0.05 },
                nodes = {
                    -- column container
                    {
                        n = G.UIT.C,
                        config = { align = "cm", minw = 5, padding = 0.05, r = 0.1, colour = G.C.CLEAR },
                        nodes = {
                            -- title row
                            {
                                n = G.UIT.R,
                                config = {
                                    padding = 0.05,
                                    align = "cm"
                                },
                                nodes = {
                                    UIBox_button({
                                        label = { localize('teo_adapted_mods3') },
                                        shadow = true,
                                        scale = scale * 0.85,
                                        colour = G.C.BOOSTER,
                                        button = "openAdaptedModsDirectory",
                                        minh = scale,
                                        minw = 9
                                    }),
                                }
                            },

                            -- search row
                            {
                                n = G.UIT.R,
                                config = { align = "cm", padding = 0.05 },
                                nodes = {
                                    create_text_input({
                                        id = 'teo_mods_search_input',
                                        ref_table = TEO_MODS_SEARCH,
                                        ref_value = 'query',
                                        max_length = 40,
                                        prompt_text = TEO_UI.L('teo_mods_search_placeholder', '搜索模组名'),
                                        w = 9,
                                        h = 0.55,
                                        text_scale = 0.38,
                                    }),
                                }
                            },

                            -- dynamic content rendered in this row container
                            -- list of 4 x 4 mods on the current page
                            {
                                n = G.UIT.R,
                                config = {
                                    padding = 0.05,
                                    align = "cm",
                                    minh = 5,
                                    minw = 5
                                },
                                nodes = {
                                    { n = G.UIT.O, config = { align = "cm", id = 'teo_mods_list', object = Moveable() } },
                                }
                            },

                            -- page selector, rebuilt whenever the result set changes
                            {
                                n = G.UIT.R,
                                config = { align = "cm", padding = 0.05, minh = 0.9, minw = 5 },
                                nodes = {
                                    { n = G.UIT.O, config = { align = "cm", id = 'teo_mods_pager', object = Moveable() } },
                                }
                            }
                        }
                    },
                }
            },
        }
    }
end

function TEO_create_UIBox_mods_button()
    return (create_UIBox_generic_options({
        back_func = 'exit_teo_mods',
        contents = {
            {
                n = G.UIT.R,
                config = {
                    padding = 0,
                    align = "cm"
                },
                nodes = {
                    create_tabs({
                        snap_to_nav = true,
                        colour = G.C.BOOSTER,
                        tabs = {
                            {
                                label = localize('teo_adapted_mods2') or '已适配的模组',
                                chosen = true,
                                tab_definition_function = function()
                                    local tab_args = {
                                        updateFunctions = {
                                            teo_mods_list = G.FUNCS.update_teo_mod_list,
                                            teo_mods_pager = G.FUNCS.update_teo_mods_pager,
                                        },
                                        staticPageDefinition = TEO.GUI.staticModListContent()
                                    }
                                    local dynamic_manager = TEO_get_dynamic_ui_manager()
                                    local tab_def = TEO_call_dynamic_init_tab(dynamic_manager, tab_args)
                                    if tab_def then return tab_def end
                                    return TEO.GUI.DynamicUIManager.initTab(tab_args)
                                end
                            },

                        }
                    })
                }
            }
        }
    }))
end

G.FUNCS.exit_teo_mods = function()
    G.ACTIVE_MOD_UI = nil

    -- 检查是否使用运行时模式
    local use_runtime = TEO.config and TEO.config.use_runtime_override or false

    if use_runtime then
        -- 运行时模式：不需要重载，直接返回
        -- 因为内存覆盖已经即时生效了
        TEO_dbg_print('[TEOcean] 运行时模式，无需重载')
        if TEO and TEO.id and G.FUNCS["openModUI_" .. TEO.id] then
            G.FUNCS["openModUI_" .. TEO.id]()
        else
            G.FUNCS.exit_overlay_menu()
        end
    else
        -- 磁盘模式：检查是否有配置变化
        local current_config = TEO.config.clicked_list
        local initial_config = TEO.initial_config_state
        local need_reload = false

        if initial_config then
            for k, v in pairs(current_config) do
                if initial_config[k] ~= v then
                    need_reload = true
                    break
                end
            end
            -- 也要检查反向，防止从nil变为false/true的情况
            if not need_reload then
                for k, v in pairs(initial_config) do
                    if current_config[k] ~= v then
                        need_reload = true
                        break
                    end
                end
            end
        end

        if need_reload then
            -- 执行手动重载（磁盘模式需要）
            print('[TEOcean] 磁盘模式检测到配置变化，执行重载')
            G.FUNCS.TEOcean_manual_reload()
        else
            -- 返回之前的配置页面 (TEO Config Tab)
            if TEO and TEO.id and G.FUNCS["openModUI_" .. TEO.id] then
                G.FUNCS["openModUI_" .. TEO.id]()
            else
                G.FUNCS.exit_overlay_menu()
            end
        end
    end
end

G.FUNCS.TEOcean_adapted_mods_button = function()
    G.SETTINGS.paused = true
    if SMODS then
        -- 兼容新版 SMODS：确保打开任意 mod UI 时至少有一个默认 tab 可选中
        SMODS.LAST_SELECTED_MOD_TAB = "mod_desc"
    end
    -- 保存初始配置状态以供退出时对比
    TEO.initial_config_state = copy_table(TEO.config.clicked_list or {})

    G.FUNCS.overlay_menu({
        definition = TEO_create_UIBox_mods_button()
    })
end

local function TEO_api_provider_label(provider)
    local key = (TEO_get_ai_provider_key and TEO_get_ai_provider_key(provider)) or "openai"
    if key == "index" then
        return localize('teo_api_provider_index') or "Index-Translate 免费接口"
    elseif key == "claude" then
        return localize('teo_api_provider_claude') or "Claude 接口"
    elseif key == "gemini" then
        return localize('teo_api_provider_gemini') or "Gemini 接口"
    end
    return localize('teo_api_provider_openai') or "OpenAI 兼容接口"
end

local function TEO_apply_api_preset(url, model, format)
    local mod = TEO_get_mod()
    if not (mod and mod.config) then return end
    if url then mod.config.api_url = url end
    if model then mod.config.api_model = model end
    if format then mod.config.api_format = format end
    TEO_save_configs()
    TEO._api_key_display_config = nil
    TEO_set_mobile_text_input(false)
    G.E_MANAGER:add_event(Event({
        timer = "REAL",
        blockable = false,
        blocking = false,
        trigger = "immediate",
        func = function()
            G.FUNCS.TEOcean_ask_api_key()
            return true
        end
    }))
end

G.FUNCS.TEOcean_api_preset_index = function()
    TEO_apply_api_preset(TEO_INDEX_API_BASE .. "/chat/completions", TEO_INDEX_DEFAULT_MODEL, "index")
end

G.FUNCS.TEOcean_api_preset_openai = function()
    TEO_apply_api_preset("https://api.openai.com/v1/chat/completions", "gpt-4o-mini", "openai")
end

G.FUNCS.TEOcean_api_preset_deepseek = function()
    TEO_apply_api_preset("https://api.deepseek.com/v1/chat/completions", "deepseek-chat", "openai")
end

G.FUNCS.TEOcean_api_preset_claude = function()
    TEO_apply_api_preset("https://api.anthropic.com/v1/messages", "claude-sonnet-4-5", "claude")
end

G.FUNCS.TEOcean_api_preset_gemini = function()
    TEO_apply_api_preset("https://generativelanguage.googleapis.com/v1beta", "gemini-2.5-flash", "gemini")
end

G.FUNCS.TEOcean_api_preset_selected = function(e)
    local mod = TEO_get_mod()
    if not (mod and mod.config) then return end
    local value = e and e.config and e.config.value
    if type(value) ~= "string" then return end
    local provider = TEO_detect_ai_provider and
        TEO_detect_ai_provider(mod.config.api_url or "", mod.config.api_format or "auto") or "openai"
    local current_key = (TEO_get_ai_provider_key and TEO_get_ai_provider_key(provider)) or provider
    local url_lower = (mod.config.api_url or ""):lower()
    local same = current_key == value
        and not (value == "openai" and url_lower:find("deepseek", 1, true))
        and not (value == "deepseek" and not url_lower:find("deepseek", 1, true))
    if same then return end
    local apply_func = G.FUNCS["TEOcean_api_preset_" .. value]
    if apply_func then apply_func() end
end

local function TEO_select_index_model(model)
    local mod = TEO_get_mod()
    if not (mod and mod.config) then return end

    local cfg = TEO._api_key_display_config
    if cfg then
        cfg.api_model = model
        TEO._api_form_dirty = true
    else
        mod.config.api_model = model
        mod.config.api_format = "index"
        TEO_save_configs()
    end

    TEO_set_mobile_text_input(false)
    G.E_MANAGER:add_event(Event({
        timer = "REAL",
        blockable = false,
        blocking = false,
        trigger = "immediate",
        func = function()
            G.FUNCS.TEOcean_ask_api_key()
            return true
        end
    }))
end

G.FUNCS.TEOcean_api_model_2b = function()
    TEO_select_index_model("Index-Translate-2B")
end

G.FUNCS.TEOcean_api_model_9b = function()
    TEO_select_index_model("Index-Translate-9B")
end

G.FUNCS.TEOcean_api_model_35b = function()
    TEO_select_index_model("Index-Translate-35B-A3B")
end

local function TEO_validate_api_form(cfg, provider_key)
    cfg = cfg or {}
    local errors = {}
    local function trim(value)
        if TEO_trim_string then return TEO_trim_string(value or "") end
        return tostring(value or ""):match("^%s*(.-)%s*$")
    end

    local url = trim(cfg.api_url)
    local model = trim(cfg.api_model)
    local key = trim(cfg.api_key)

    if url == "" then
        errors.api_url = TEO_UI.L('teo_form_err_url_empty', '请填写 API URL')
    elseif not (url:match("^https://") or url:match("^http://")) then
        errors.api_url = TEO_UI.L('teo_form_err_url_scheme', 'URL 需要以 http:// 或 https:// 开头')
    end

    if model == "" then
        errors.api_model = TEO_UI.L('teo_form_err_model_empty', '请填写模型名称')
    end

    if provider_key ~= "index" and key == "" then
        errors.api_key = TEO_UI.L('teo_form_err_key_empty', '当前接口需要 API Key')
    end

    return errors
end

local function TEO_clear_api_form_field(field)
    local cfg = TEO._api_key_display_config
    if not (cfg and field) then return end
    cfg[field] = ""
    if field == "api_key" then
        cfg._original_api_key = ""
    end
    TEO._api_form_dirty = true
    TEO_set_mobile_text_input(false)
    G.FUNCS.TEOcean_ask_api_key()
end

G.FUNCS.TEOcean_clear_field_api_url = function() TEO_clear_api_form_field("api_url") end
G.FUNCS.TEOcean_clear_field_api_model = function() TEO_clear_api_form_field("api_model") end
G.FUNCS.TEOcean_clear_field_api_key = function() TEO_clear_api_form_field("api_key") end
G.FUNCS.TEOcean_clear_field_api_glossary = function() TEO_clear_api_form_field("api_glossary") end

G.FUNCS.TEOcean_ask_api_key = function()
    TEO_patch_backspace_repeat()
    if G.FUNCS and G.FUNCS.TEOcean_blur_input then
        G.FUNCS.TEOcean_blur_input()
    else
        TEO_set_mobile_text_input(false)
    end
    local pending_errors = TEO._api_form_errors
    TEO._api_form_errors = nil

    local mod = TEO_get_mod()
    mod.config.api_url = mod.config.api_url or ""
    mod.config.api_model = mod.config.api_model or ""
    mod.config.api_key = mod.config.api_key or ""
    mod.config.api_glossary = mod.config.api_glossary or ""

    if not (TEO._api_form_dirty and TEO._api_key_display_config) then
        TEO._api_key_display_config = {
            api_url = mod.config.api_url,
            api_model = mod.config.api_model,
            api_key = mod.config.api_key ~= "" and string.rep("*", #mod.config.api_key) or "",
            api_glossary = mod.config.api_glossary,
            _original_api_key = mod.config.api_key
        }
    end
    TEO._api_form_dirty = nil

    local display_cfg = TEO._api_key_display_config
    local provider = TEO_detect_ai_provider and
        TEO_detect_ai_provider(display_cfg.api_url, mod.config.api_format or "auto") or "openai"
    local provider_key = (TEO_get_ai_provider_key and TEO_get_ai_provider_key(provider)) or provider
    local is_index = provider_key == "index"

    local function row(nodes, padding)
        return { n = G.UIT.R, config = { align = 'cm', padding = padding or 0.05 }, nodes = nodes }
    end

    local function text_node(text, scale, colour, shadow)
        return { n = G.UIT.T, config = { text = text, scale = scale or 0.33, colour = colour or G.C.UI.TEXT_LIGHT, shadow = shadow } }
    end

    local function action(label_text, button, colour, minw)
        return UIBox_button({
            button = button,
            label = { label_text },
            col = true,
            minw = minw or 2.6,
            minh = 0.6,
            scale = 0.35,
            colour = colour,
            shadow = true
        })
    end

    local FIELD_LABEL_W = 2.6

    local function field_input(id, ref_value, max_length, placeholder)
        return create_text_input({
            id = id,
            ref_table = TEO._api_key_display_config,
            ref_value = ref_value,
            max_length = max_length,
            prompt_text = placeholder,
            extended_corpus = true,
            w = 8,
            h = 0.8,
        })
    end

    local function field_row(label_text, input_node, error_text, clear_func)
        return TEO_UI.form_item({
            label = label_text,
            input = input_node,
            error = error_text,
            trailing = clear_func and TEO_UI.clear_button(clear_func) or nil,
            label_w = FIELD_LABEL_W,
        })
    end

    local key_label = is_index
        and (localize('teo_api_key_label_optional') or "API Key（免费接口可留空）")
        or (localize('teo_api_key_label') or "API Key")

    local form_errors = pending_errors or {}

    local field_nodes = {
        field_row(localize('teo_api_url_label') or "API URL",
            field_input("teo_cfg_url_input", "api_url", 220,
                localize('teo_api_url_placeholder') or "https://api.example.com/v1/chat/completions"),
            form_errors.api_url,
            "TEOcean_clear_field_api_url"),
        field_row(localize('teo_api_model_label') or "Model",
            field_input("teo_cfg_model_input", "api_model", 120,
                localize('teo_api_model_placeholder') or "Index-Translate-35B-A3B"),
            form_errors.api_model,
            "TEOcean_clear_field_api_model"),
        field_row(key_label,
            field_input("teo_cfg_key_input", "api_key", 120,
                localize('teo_api_key_placeholder') or "sk-..."),
            form_errors.api_key,
            "TEOcean_clear_field_api_key"),
        field_row(localize('teo_api_glossary_label') or "术语表（可选）",
            field_input("teo_cfg_glossary_input", "api_glossary", 300,
                localize('teo_api_glossary_placeholder') or "碳纤维:carbon fiber, 抗裂缝:crack resistance"),
            form_errors.api_glossary,
            "TEOcean_clear_field_api_glossary"),
    }

    local url_lower = (display_cfg.api_url or ""):lower()
    TEO._api_preset_dropdown = {
        preset = provider_key == "openai"
            and (url_lower:find("deepseek", 1, true) and "deepseek" or "openai")
            or provider_key,
    }

    local preset_display = {
        index = localize('teo_api_preset_index') or "Index 免费",
        deepseek = localize('teo_api_preset_deepseek') or "DeepSeek",
        openai = localize('teo_api_preset_openai') or "OpenAI",
        claude = localize('teo_api_preset_claude') or "Claude",
        gemini = localize('teo_api_preset_gemini') or "Gemini",
    }

    local preset_dropdown = nil
    if SMODS and SMODS.GUI and SMODS.GUI.dropdown_select then
        preset_dropdown = SMODS.GUI.dropdown_select({
            id = 'teo_api_preset_dropdown',
            ref_table = TEO._api_preset_dropdown,
            ref_value = 'preset',
            options = { 'index', 'deepseek', 'openai', 'claude', 'gemini' },
            callback = 'TEOcean_api_preset_selected',
            display_choice_func = function(opt) return preset_display[opt] or opt end,
            colour = G.C.GREY,
            minw = 3.2,
            scale = 0.35,
        })
    end

    local subtitle = is_index
        and (localize('teo_api_subtitle_index') or "B 站免费公共接口，无需 API Key，请求过快可能被限流")
        or (localize('teo_api_subtitle') or "支持 DeepSeek / OpenAI 兼容 / Claude / Gemini 接口，需要 API Key")

    local main_nodes = {
        row({ text_node(localize('teo_api_settings_popup_title') or localize('teo_api_key_popup_title')
            or "AI API Settings", 0.5, G.C.UI.TEXT_LIGHT, true) }, 0.08),
        row({ text_node(subtitle, 0.28, { 1, 1, 1, 0.6 }, true) }, 0.04),
    }

    if pending_errors then
        main_nodes[#main_nodes + 1] = TEO_UI.alert({
            kind = 'error',
            text = TEO_UI.L('teo_api_alert_invalid', '配置未保存，请修正下方标红的字段'),
            wrap = 8.4,
        })
    end

    main_nodes[#main_nodes + 1] = TEO_UI.form_item({
        label = localize('teo_api_presets') or "接口预设",
        input = {
            n = G.UIT.C,
            config = { align = 'cl' },
            nodes = { preset_dropdown or text_node('-', 0.3, G.C.UI.TEXT_DARK) }
        },
        label_w = FIELD_LABEL_W,
    })

    if is_index then
        local model_items = {}
        local current_model = TEO._api_key_display_config.api_model
        for _, item in ipairs({
            { label = "2B", button = "TEOcean_api_model_2b", model = "Index-Translate-2B" },
            { label = "9B", button = "TEOcean_api_model_9b", model = "Index-Translate-9B" },
            { label = "35B-A3B", button = "TEOcean_api_model_35b", model = "Index-Translate-35B-A3B" },
        }) do
            model_items[#model_items + 1] = {
                label = item.label,
                button = item.button,
                active = current_model == item.model,
            }
        end
        main_nodes[#main_nodes + 1] = TEO_UI.form_item({
            label = localize('teo_api_index_models') or "免费模型",
            input = {
                n = G.UIT.C,
                config = { align = 'cl' },
                nodes = { TEO_UI.segmented({ items = model_items }) }
            },
            label_w = FIELD_LABEL_W,
        })
    end

    for _, node in ipairs(field_nodes) do
        main_nodes[#main_nodes + 1] = node
    end

    main_nodes[#main_nodes + 1] = row({
        action(localize('teo_b_paste') or "粘贴", "TEOcean_paste_api_key", G.C.GREEN, 2.6),
        action(localize('teo_b_get_key') or "获取API文档", "TEOcean_get_api_key_url", G.C.ORANGE, 2.6),
    }, 0.05)
    main_nodes[#main_nodes + 1] = row({
        action(localize('teo_b_test_api') or "检测可用性", "TEOcean_test_api_key", G.C.BLUE, 2.6),
        action(localize('teo_b_cancel') or "取消", "TEOcean_cancel_api_key", G.C.GREY, 2.6),
    }, 0.05)
    main_nodes[#main_nodes + 1] = row({
        action(localize('teo_b_set') or "确认", "TEOcean_save_api_key_display", G.C.BOOSTER, 5.6),
    }, 0.05)

    G.FUNCS.overlay_menu({
        definition = {
            n = G.UIT.ROOT,
            config = {
                align = "cm",
                minw = G.ROOM.T.w * 5,
                minh = G.ROOM.T.h * 5,
                padding = 0.1,
                r = 0.1,
                colour = { G.C.GREY[1], G.C.GREY[2], G.C.GREY[3], 0.7 }
            },
            nodes = {
                {
                    n = G.UIT.R,
                    config = { align = "cm", minh = 1, r = 0.3, padding = 0.07, minw = 1, colour = G.C.JOKER_GREY, emboss = 0.1 },
                    nodes = {
                        {
                            n = G.UIT.C,
                            config = { align = "cm", minh = 1, r = 0.2, padding = 0.2, minw = 1, colour = G.C.L_BLACK },
                            nodes = main_nodes
                        }
                    }
                }
            }
        }
    })
end

G.FUNCS.TEOcean_save_api_key_display = function(e)
    if TEO._api_key_display_config then
        local mod = TEO_get_mod()
        local cfg = TEO._api_key_display_config
        local new_url = TEO_trim_string and TEO_trim_string(cfg.api_url) or (cfg.api_url or "")
        local new_model = TEO_trim_string and TEO_trim_string(cfg.api_model) or (cfg.api_model or "")
        local key_input = TEO_trim_string and TEO_trim_string(cfg.api_key) or (cfg.api_key or "")
        local old_key = cfg._original_api_key or mod.config.api_key or ""

        local provider = TEO_detect_ai_provider and TEO_detect_ai_provider(new_url, "auto") or "openai"
        local provider_key = (TEO_get_ai_provider_key and TEO_get_ai_provider_key(provider)) or provider

        local errors = TEO_validate_api_form({
            api_url = new_url,
            api_model = new_model,
            api_key = key_input,
        }, provider_key)

        if next(errors) then
            TEO._api_form_errors = errors
            TEO._api_form_dirty = true
            TEO_set_mobile_text_input(false)
            G.FUNCS.TEOcean_ask_api_key()
            return
        end

        local is_unchanged_mask = (key_input:match("^%*+$") ~= nil) and #old_key > 0 and #key_input == #old_key
        local final_key = is_unchanged_mask and old_key or key_input

        mod.config.api_url = new_url
        mod.config.api_model = new_model
        mod.config.api_key = final_key
        mod.config.api_glossary = TEO_trim_string and TEO_trim_string(cfg.api_glossary) or (cfg.api_glossary or "")
        mod.config.api_format = TEO_detect_ai_provider and TEO_detect_ai_provider(new_url, "auto") or "auto"
        TEO_save_configs()

        print("[TEOcean] AI API 配置已保存 (Key hidden)")
    end
    TEO._api_form_errors = nil
    TEO._api_form_dirty = nil
    TEO._api_key_display_config = nil
    TEO_set_mobile_text_input(false)
    if TEO and TEO.id and G.FUNCS["openModUI_" .. TEO.id] then
        G.FUNCS["openModUI_" .. TEO.id]()
    else
        G.FUNCS.exit_overlay_menu()
    end
end

G.FUNCS.TEOcean_save_api_key = function()
    -- Legacy function, redirect to new one
    G.FUNCS.TEOcean_save_api_key_display()
end

G.FUNCS.TEOcean_cancel_api_key = function()
    TEO._api_form_errors = nil
    TEO._api_form_dirty = nil
    TEO._api_key_display_config = nil
    TEO_set_mobile_text_input(false)
    if TEO and TEO.id and G.FUNCS["openModUI_" .. TEO.id] then
        G.FUNCS["openModUI_" .. TEO.id]()
    else
        G.FUNCS.exit_overlay_menu()
    end
end

G.FUNCS.TEOcean_clear_api_key = function()
    local mod = TEO_get_mod()
    if mod and mod.config then
        local target_field = TEO_get_active_api_input_field()

        mod.config[target_field] = ""

        if TEO._api_key_display_config then
            TEO._api_key_display_config[target_field] = ""
            if target_field == "api_key" then
                TEO._api_key_display_config._original_api_key = ""
            end
        end

        TEO_save_configs()
        print("[TEOcean] 已清空字段: " .. tostring(target_field))
        TEO_set_mobile_text_input(false)
        -- 刷新弹窗显示
        G.FUNCS.TEOcean_ask_api_key()
    end
end

G.FUNCS.TEOcean_blur_input = function()
    G.CONTROLLER.text_input_hook = nil
    G.CONTROLLER.text_input_id = nil
    TEO_set_mobile_text_input(false)
end

G.FUNCS.TEOcean_get_api_key_url = function()
    if love and love.system then
        local mod = TEO_get_mod()
        local cfg = (mod and mod.config) or {}
        local provider = TEO_detect_ai_provider and TEO_detect_ai_provider(cfg.api_url or "", cfg.api_format or "auto") or
            "openai"
        if provider == "index" then
            love.system.openURL("https://index-translate.bilibili.com")
        elseif provider == "claude" then
            love.system.openURL("https://console.anthropic.com/settings/keys")
        elseif provider == "gemini" then
            love.system.openURL("https://aistudio.google.com/app/apikey")
        else
            love.system.openURL("https://platform.deepseek.com/api_keys")
        end
    end
end

G.FUNCS.TEOcean_paste_api_key = function()
    local mod = TEO_get_mod()
    if love and love.system and TEO._api_key_display_config then
        local clipboard_text = love.system.getClipboardText()
        if clipboard_text and clipboard_text ~= "" then
            -- Remove any leading/trailing whitespace
            clipboard_text = clipboard_text:match("^%s*(.-)%s*$")
            local target_field = TEO_get_active_api_input_field()
            local display_value = clipboard_text

            if target_field == "api_key" then
                display_value = string.rep("*", #clipboard_text)
                TEO._api_key_display_config._original_api_key = clipboard_text
            end

            TEO._api_key_display_config[target_field] = display_value
            -- Also save immediately to real config
            mod.config[target_field] = clipboard_text
            TEO_save_configs()
            TEO_set_mobile_text_input(false)
            print("[TEOcean] 字段已从剪贴板粘贴: " .. tostring(target_field))
            -- Refresh the popup to show the pasted content
            G.FUNCS.TEOcean_ask_api_key()
        else
            print("[TEOcean] Clipboard is empty")
        end
    end
end

G.FUNCS.openAiCacheDirectory = function()
    if love and love.system then
        love.system.openURL(TEO.path .. 'impl/ai/')
    end
end

-- AI缓存管理弹窗
G.FUNCS.TEOcean_ai_cache_manager = function()
    local cached_mods = TEO_get_ai_cached_mods and TEO_get_ai_cached_mods() or {}

    local name_w = 7.4
    local count_w = 1.2
    local action_w = 1.5

    local mod_list_nodes = {}

    if #cached_mods == 0 then
        mod_list_nodes[#mod_list_nodes + 1] = TEO_UI.empty({
            glyph = '0',
            title = TEO_UI.L('teo_no_ai_cache', '暂无 AI 缓存'),
            lines = {
                TEO_UI.L('teo_no_ai_cache_hint1', '翻译过的卡牌会自动缓存到 impl/ai/'),
                TEO_UI.L('teo_no_ai_cache_hint2', '下次启动直接读取，不会重复请求'),
            },
            action = {
                label = TEO_UI.L('teo_open_cache_dir', '打开缓存目录'),
                button = 'openAiCacheDirectory',
            },
        })
    else
        mod_list_nodes[#mod_list_nodes + 1] = TEO_UI.table_header({
            cells = {
                { label = TEO_UI.L('teo_cache_col_mod', '模组'), w = name_w, align = 'cl' },
                { label = TEO_UI.L('teo_cache_col_count', '条目'), w = count_w, align = 'cr' },
                { label = TEO_UI.L('teo_cache_col_action', '操作'), w = action_w, align = 'cr' },
            },
        })

        for index, mod_info in ipairs(cached_mods) do
            local button_func_name = "TEOcean_clear_ai_cache_" .. mod_info.id
            G.FUNCS[button_func_name] = function()
                if TEO_clear_ai_cache_for_mod then
                    local success = TEO_clear_ai_cache_for_mod(mod_info.id)
                    if success then
                        print('[TEOcean] 已清除Mod AI缓存:', mod_info.id)
                        G.FUNCS.TEOcean_ai_cache_manager()
                    else
                        print('[TEOcean] 清除Mod AI缓存失败:', mod_info.id)
                    end
                end
            end

            mod_list_nodes[#mod_list_nodes + 1] = {
                n = G.UIT.R,
                config = {
                    align = "cm",
                    padding = 0.04,
                    minh = 0.62,
                    r = 0.1,
                    colour = (index % 2 == 0) and HEX('1B2027') or G.C.BLACK
                },
                nodes = {
                    {
                        n = G.UIT.C,
                        config = { align = "cl", padding = 0.06, minw = name_w, maxw = name_w },
                        nodes = {
                            {
                                n = G.UIT.T,
                                config = { text = mod_info.name, scale = 0.36, colour = G.C.WHITE, shadow = true }
                            }
                        }
                    },
                    {
                        n = G.UIT.C,
                        config = { align = "cr", padding = 0.06, minw = count_w, maxw = count_w },
                        nodes = {
                            {
                                n = G.UIT.T,
                                config = {
                                    text = tostring(mod_info.card_count),
                                    scale = 0.34,
                                    colour = G.C.UI.TEXT_LIGHT
                                }
                            }
                        }
                    },
                    {
                        n = G.UIT.C,
                        config = { align = "cr", padding = 0.04, minw = action_w, maxw = action_w },
                        nodes = {
                            UIBox_button({
                                button = button_func_name,
                                label = { localize('teo_clear_cache') or '清除' },
                                minw = 1.2,
                                minh = 0.5,
                                scale = 0.35,
                                colour = HEX('E76F51')
                            })
                        }
                    }
                }
            }
        end
    end

    G.FUNCS.overlay_menu({
        definition = {
            n = G.UIT.ROOT,
            config = {
                align = "cm",
                minw = G.ROOM.T.w*5,
                minh = G.ROOM.T.h*5,
                padding = 0.1,
                r = 0.1,
                colour = G.C.BLACK
            },
            nodes = {
                {
                    n = G.UIT.C,
                    config = { align = "cm", padding = 0.1, minh = 6, minw = 10 },
                    nodes = {
                        {
                            n = G.UIT.R,
                            config = { align = "cm", padding = 0.2 },
                            nodes = {
                                { n = G.UIT.T, config = { text = localize('teo_ai_cache_manager') or 'AI缓存管理', scale = 0.5, colour = G.C.UI.TEXT_LIGHT } }
                            }
                        },
                        {
                            n = G.UIT.R,
                            config = { align = "cm", padding = 0.1 },
                            nodes = mod_list_nodes
                        },
                        #cached_mods > 0 and {
                            n = G.UIT.R,
                            config = { align = "cm", padding = 0.2 },
                            nodes = {
                                UIBox_button({
                                    button = "TEOcean_clear_all_ai_cache",
                                    label = { localize('teo_clear_all_cache') or '清除全部AI缓存' },
                                    minw = 2.5,
                                    minh = 0.8,
                                    scale = 0.4,
                                    colour = HEX('E76F51') -- Burnt Orange
                                })
                            }
                        } or nil,
                        {
                            n = G.UIT.R,
                            config = { align = "cm", padding = 0.2 },
                            nodes = {
                                UIBox_button({
                                    button = "TEOcean_ai_cache_manager_exit",
                                    label = { localize('b_back') or '返回' },
                                    minw = 2.5,
                                    minh = 0.8,
                                    scale = 0.4,
                                    colour = HEX('2A9D8F') -- Teal Ocean
                                })
                            }
                        }
                    }
                }
            }
        }
    })
end

-- 退出AI缓存管理
G.FUNCS.TEOcean_ai_cache_manager_exit = function()
    if TEO and TEO.id and G.FUNCS["openModUI_" .. TEO.id] then
        G.FUNCS["openModUI_" .. TEO.id]()
    else
        G.FUNCS.exit_overlay_menu()
    end
end

-- 清除全部AI缓存
G.FUNCS.TEOcean_clear_all_ai_cache = function()
    if TEO_clear_all_ai_cache then
        local success = TEO_clear_all_ai_cache()
        if success then
            print('[TEOcean] 已清除全部AI缓存')
            -- 刷新弹窗
            G.FUNCS.TEOcean_ai_cache_manager()
        else
            print('[TEOcean] 清除全部AI缓存失败')
        end
    end
end

-- ====================
-- API Key 测试相关函数
-- ====================

-- 打开翻译测试页面
G.FUNCS.TEOcean_test_api_key = function()
    TEO_patch_backspace_repeat()
    if G.FUNCS and G.FUNCS.TEOcean_blur_input then
        G.FUNCS.TEOcean_blur_input()
    else
        TEO_set_mobile_text_input(false)
    end
    local mod = TEO_get_mod()

    -- 创建测试页面的临时配置
    local placeholder = localize('teo_test_result_placeholder') or "等待翻译..."
    if not TEO._test_translation_config then
        TEO._test_translation_config = {
            input_text = "Hello, World!",
            result_text = placeholder,
            result_color = G.C.UI.TEXT_LIGHT,
            is_loading = false
        }
    end
    -- 注意：不再重置 result_text，保留当前值（可能是翻译结果）

    G.FUNCS.overlay_menu({
        definition = {
            n = G.UIT.ROOT,
            config = {
                align = "cm",
                minw = G.ROOM.T.w * 5,
                minh = G.ROOM.T.h * 5,
                padding = 0.1,
                r = 0.1,
                colour = { G.C.GREY[1], G.C.GREY[2], G.C.GREY[3], 0.7 }
            },
            nodes = {
                {
                    n = G.UIT.R,
                    config = { align = "cm", minh = 1, r = 0.3, padding = 0.07, minw = 1, colour = G.C.JOKER_GREY, emboss = 0.1 },
                    nodes = {
                        {
                            n = G.UIT.C,
                            config = { align = "cm", padding = 0.2, minw = 1, minh = 1, r = 0.2, colour = G.C.L_BLACK },
                            nodes = {
                        -- 标题
                        {
                            n = G.UIT.R,
                            config = { align = "cm", padding = 0.15 },
                            nodes = {
                                { n = G.UIT.T, config = { text = localize('teo_test_translation_title') or "翻译测试", scale = 0.5, colour = G.C.UI.TEXT_LIGHT, shadow = true } }
                            }
                        },
                        -- 当前接口
                        {
                            n = G.UIT.R,
                            config = { align = "cm", padding = 0.02 },
                            nodes = {
                                {
                                    n = G.UIT.T,
                                    config = {
                                        text = (localize('teo_api_current') or "当前接口：") ..
                                            TEO_api_provider_label(TEO_detect_ai_provider and
                                                TEO_detect_ai_provider(mod.config.api_url or "",
                                                    mod.config.api_format or "auto") or "openai") ..
                                            " · " .. tostring(mod.config.api_model or ""),
                                        scale = 0.3,
                                        colour = G.C.UI.TEXT_LIGHT
                                    }
                                }
                            }
                        },
                        -- 输入区域标题
                        {
                            n = G.UIT.R,
                            config = { align = "cm", padding = 0.05 },
                            nodes = {
                                { n = G.UIT.T, config = { text = localize('teo_test_input_label') or "输入要翻译的文本:", scale = 0.35, colour = G.C.UI.TEXT_LIGHT } }
                            }
                        },
                        -- 输入框
                        {
                            n = G.UIT.R,
                            config = { align = "cm", padding = 0.1 },
                            nodes = {
                                create_text_input({
                                    id = "teo_test_text_input",
                                    ref_table = TEO._test_translation_config,
                                    ref_value = "input_text",
                                    max_length = 200,
                                    prompt_text = localize('teo_test_input_placeholder') or "输入英文文本...",
                                    extended_corpus = true,
                                    w = 9,
                                    h = 0.8,
                                })
                            }
                        },
                        -- 清空和粘贴按钮行
                        {
                            n = G.UIT.R,
                            config = { align = "cm", padding = 0.05 },
                            nodes = {
                                {
                                    n = G.UIT.C,
                                    config = { align = "cm", padding = 0.05 },
                                    nodes = {
                                        UIBox_button({
                                            button = "TEOcean_test_clear_input",
                                            label = { localize('teo_b_clear') or "清空" },
                                            minw = 1.5,
                                            scale = 0.35,
                                            colour = G.C.RED
                                        })
                                    }
                                },
                                {
                                    n = G.UIT.C,
                                    config = { align = "cm", padding = 0.05 },
                                    nodes = {
                                        UIBox_button({
                                            button = "TEOcean_test_paste_input",
                                            label = { localize('teo_b_paste') or "粘贴" },
                                            minw = 1.5,
                                            scale = 0.35,
                                            colour = G.C.GREEN
                                        })
                                    }
                                }
                            }
                        },
                        -- 翻译按钮
                        {
                            n = G.UIT.R,
                            config = { align = "cm", padding = 0.1 },
                            nodes = {
                                UIBox_button({
                                    button = "TEOcean_do_test_translation",
                                    label = { localize('teo_b_translate') or "翻译" },
                                    minw = 2.5,
                                    scale = 0.4,
                                    colour = G.C.BOOSTER
                                })
                            }
                        },
                        -- 结果区域标题
                        {
                            n = G.UIT.R,
                            config = { align = "cm", padding = 0.05 },
                            nodes = {
                                { n = G.UIT.T, config = { text = localize('teo_test_result_label') or "翻译结果:", scale = 0.35, colour = G.C.UI.TEXT_LIGHT } }
                            }
                        },
                        -- 结果显示区域 - 使用带 ref 的简单文本
                        {
                            n = G.UIT.R,
                            config = { align = "cm", padding = 0.1 },
                            nodes = {
                                {
                                    n = G.UIT.C,
                                    config = { align = "cm", minw = 8.5, minh = 1.5, r = 0.1, colour = G.C.BLACK, emboss = 0.05 },
                                    nodes = {
                                        {
                                            n = G.UIT.T,
                                            config = {
                                                text = TEO._test_translation_config.result_text,
                                                scale = 0.35,
                                                colour = TEO._test_translation_config.result_color,
                                                ref_table = TEO._test_translation_config,
                                                ref_value = "result_text",
                                                colour_ref_table = TEO._test_translation_config,
                                                colour_ref_value = "result_color",
                                            }
                                        }
                                    }
                                }
                            }
                        },
                        -- 返回按钮
                        {
                            n = G.UIT.R,
                            config = { align = "cm", padding = 0.15 },
                            nodes = {
                                UIBox_button({
                                    button = "TEOcean_test_api_key_back",
                                    label = { localize('b_back') or "返回" },
                                    minw = 2.5,
                                    scale = 0.4,
                                    colour = G.C.BLUE,
                                    shadow = true
                                })
                            }
                        }
                        }
                    }
                }
                }
            }
        }
    })
end

-- 更新结果显示 - 重新打开页面
local function update_result_display()
    local config = TEO._test_translation_config
    if not config then
        print("[TEOcean] update_result_display: config 为 nil")
        return
    end

    -- 重新打开页面以刷新显示
    G.FUNCS.TEOcean_test_api_key()
    print("[TEOcean] 已更新显示: " .. tostring(config.result_text))
end

-- 执行翻译测试
G.FUNCS.TEOcean_do_test_translation = function()
    local mod = TEO_get_mod()
    local config = TEO._test_translation_config

    if not config then return end

    local input_text = config.input_text

    if not input_text or input_text == "" then
        config.result_text = localize('teo_test_error_empty') or "请输入要翻译的文本"
        config.result_color = G.C.RED
        update_result_display()
        return
    end

    if not (TEO_has_required_ai_config and TEO_has_required_ai_config(mod.config)) then
        config.result_text = localize('teo_test_error_missing_config') or "请先配置 API URL、Model 和 API Key"
        config.result_color = G.C.RED
        update_result_display()
        return
    end

    -- 显示加载状态
    config.result_text = localize('teo_test_translating') or "正在翻译..."
    config.result_color = G.C.UI.TEXT_DARK
    update_result_display()

    -- 调用翻译函数
    TEO_test_translation(input_text, function(success, result, error_message)
        if success then
            config.result_text = result
            config.result_color = G.C.GREEN
            print("[TEOcean] 翻译测试成功: " .. result)
        else
            config.result_text = (localize('teo_test_error_prefix') or "错误: ") .. (error_message or "未知错误")
            config.result_color = G.C.RED
            print("[TEOcean] 翻译测试失败: " .. tostring(error_message))
        end
        update_result_display()
    end)
end

-- 返回 API Key 设置页面
G.FUNCS.TEOcean_test_api_key_back = function()
    -- 清理临时配置
    TEO._test_translation_config = nil
    TEO_set_mobile_text_input(false)
    -- 返回 API Key 设置页面
    G.FUNCS.TEOcean_ask_api_key()
end

-- 清空输入框
G.FUNCS.TEOcean_test_clear_input = function()
    local config = TEO._test_translation_config
    if config then
        config.input_text = ""
        config.result_text = localize('teo_test_result_placeholder') or "等待翻译..."
        config.result_color = G.C.UI.TEXT_LIGHT
        update_result_display()
        -- 重新打开页面以刷新输入框显示
        G.FUNCS.TEOcean_test_api_key()
        print("[TEOcean] 已清空输入框")
    end
end

-- 粘贴到输入框
G.FUNCS.TEOcean_test_paste_input = function()
    local config = TEO._test_translation_config
    if config and love and love.system then
        local clipboard_text = love.system.getClipboardText()
        if clipboard_text and clipboard_text ~= "" then
            -- 去除首尾空白
            clipboard_text = clipboard_text:match("^%s*(.-)%s*$")
            -- 限制长度
            if #clipboard_text > 200 then
                clipboard_text = clipboard_text:sub(1, 200)
            end
            config.input_text = clipboard_text
            print("[TEOcean] 已粘贴文本到输入框: " .. clipboard_text)
            -- 重新打开页面以刷新输入框显示
            G.FUNCS.TEOcean_test_api_key()
        else
            print("[TEOcean] 剪贴板为空")
        end
    end
end

-- 复制翻译结果
G.FUNCS.TEOcean_test_copy_result = function()
    local config = TEO._test_translation_config
    if config and config.result_text and config.result_text ~= "" then
        if love and love.system then
            love.system.setClipboardText(config.result_text)
            print("[TEOcean] 已复制翻译结果到剪贴板")
        end
    end
end
