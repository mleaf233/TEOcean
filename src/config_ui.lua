local function action_button(button, label, colour)
    return UIBox_button({
        button = button,
        label = { label },
        minw = 2.8,
        minh = 0.8,
        scale = 0.4,
        colour = colour
    })
end

local function build_ai_alert(mod)
    local incomplete = not TEO_has_required_ai_config(mod.config)
    local triggered = TEO._ai_config_incomplete_warn
    TEO._ai_config_incomplete_warn = nil

    if not (incomplete and (mod.config.enable_ai_translation or triggered)) then
        return nil
    end

    local lines
    if mod.config.enable_ai_translation then
        lines = {
            TEO_UI.L('teo_ai_alert_enabled_line1', 'AI 翻译已开启，但接口配置不完整'),
            TEO_UI.L('teo_ai_alert_enabled_line2', '缺少 URL / 模型 / API Key 时不会发起请求'),
        }
    else
        lines = {
            TEO_UI.L('teo_ai_alert_cancel_line1', '已取消开启：接口配置不完整'),
            TEO_UI.L('teo_ai_alert_cancel_line2', '先配置好接口，再回来打开这个开关'),
        }
    end

    return TEO_UI.alert({
        kind = 'warn',
        lines = lines,
        action = {
            label = TEO_UI.L('teo_ai_alert_action', '去设置'),
            button = 'TEOcean_ask_api_key',
        },
        minw = 9.4,
        padding = 0.08,
    })
end

local function option_row(mod, option)
    local callback = option.callback or function()
        TEO_save_configs()
    end

    return {
        n = G.UIT.R,
        config = { align = 'cm' },
        nodes = {
            {
                n = G.UIT.C,
                config = { align = 'cl', padding = 0.05 },
                nodes = {
                    create_toggle({
                        label = localize(option.label_key) or option.fallback,
                        ref_table = mod.config,
                        ref_value = option.ref_value,
                        active_colour = option.active_colour,
                        callback = callback
                    })
                }
            },
            TEO_create_hover_tooltip({ tooltip_key = option.label_key })
        }
    }
end

local function build_actions(mod)
    local teo_alert = mod.mod_button_alert == true
    local adapted_button = action_button(
        'TEOcean_adapted_mods_button',
        localize('teo_adapted_mods') or '适配的模组',
        teo_alert and G.C.RED or G.C.BOOSTER
    )

    local rows = {
        {
            action_button('TEOcean_manual_reload', localize('teo_reload') or '手动重载'),
            action_button('TEOcean_ask_api_key', localize('teo_set_api_key') or '设置 AI 接口', HEX('0096C7'))
        },
        {
            action_button('TEOcean_ai_cache_manager', localize('teo_ai_cache_manager') or 'AI缓存管理', HEX('2A9D8F')),
            adapted_button
        }
    }

    local nodes = {}
    for _, buttons in ipairs(rows) do
        local columns = {}
        for _, button in ipairs(buttons) do
            columns[#columns + 1] = {
                n = G.UIT.C,
                config = { align = 'cm', minw = 3, maxw = 3, padding = 0.05 },
                nodes = { button }
            }
        end
        nodes[#nodes + 1] = {
            n = G.UIT.R,
            config = { align = 'cm', padding = 0.05 },
            nodes = columns
        }
    end

    return {
        n = G.UIT.R,
        config = { align = 'cm', padding = 0.05, emboss = 0.05, r = 0.1, colour = HEX('586E82'), minw = 6.2, maxw = 6.2 },
        nodes = nodes
    }
end

function TEO_build_config_tab(mod)
    local options = {
        { label_key = 'teo_show_original', fallback = '显示原版翻译', ref_value = 'show_original_translation' },
        { label_key = 'teo_show_original_blind', fallback = '显示盲注原版翻译', ref_value = 'show_original_blind_translation' },
        { label_key = 'teo_story', fallback = '显示故事', ref_value = 'show_story' },
        {
            label_key = 'teo_runtime_override',
            fallback = '运行时覆盖',
            ref_value = 'use_runtime_override',
            callback = function()
                TEO_save_configs()
                TEO_dbg_print(mod.config.use_runtime_override and
                    '[TEOcean] 已切换到运行时模式（内存中覆盖）' or
                    '[TEOcean] 已切换到磁盘模式（写入文件）')
            end
        },
        {
            label_key = 'teo_enable_ai',
            fallback = '启用 AI 翻译',
            ref_value = 'enable_ai_translation',
            active_colour = TEO_has_required_ai_config(mod.config) and G.C.RED or G.C.UI.BACKGROUND_INACTIVE,
            callback = function()
                if TEO_has_required_ai_config(mod.config) then
                    TEO_save_configs()
                    print(mod.config.enable_ai_translation and '[TEOcean] AI 翻译功能已启用' or
                        '[TEOcean] AI 翻译功能已禁用')
                else
                    mod.config.enable_ai_translation = false
                    TEO_save_configs()
                    TEO._ai_config_incomplete_warn = true
                    print('[TEOcean] AI 配置不完整（需要 URL / Model，第三方接口还需要 API Key），跳转至设置页面')
                    G.FUNCS.TEOcean_ask_api_key()
                end
            end
        },
        { label_key = 'teo_disable_edge_sidebar', fallback = '关闭侧边栏', ref_value = 'disable_edge_sidebar' },
        { label_key = 'teo_disable_island', fallback = '关闭灵动岛', ref_value = 'disable_dynamic_island' },
        {
            label_key = 'teo_enable_debug',
            fallback = '启用 DEBUG 模式',
            ref_value = 'enable_debug',
            callback = function()
                TEO_save_configs()
                TEO_set_debug_mode(mod.config.enable_debug)
                print(mod.config.enable_debug and '[TEOcean] DEBUG 模式已启用' or '[TEOcean] DEBUG 模式已禁用')
            end
        }
    }

    local option_nodes = {}
    for _, option in ipairs(options) do
        option_nodes[#option_nodes + 1] = option_row(mod, option)
    end

    -- 选项分成两列，避免单列过长太挤
    -- 注意：列不能设 maxw，否则内容超宽会被 Balatro 按比例压缩（字体变小）
    local option_rows = {}
    for i = 1, #option_nodes, 2 do
        local cols = {
            {
                n = G.UIT.C,
                config = { align = 'cm', minw = 4, padding = 0.05 },
                nodes = { option_nodes[i] }
            }
        }
        if option_nodes[i + 1] then
            cols[#cols + 1] = {
                n = G.UIT.C,
                config = { align = 'cm', minw = 4, padding = 0.05 },
                nodes = { option_nodes[i + 1] }
            }
        end
        option_rows[#option_rows + 1] = {
            n = G.UIT.R,
            config = { align = 'cm', padding = 0.05 },
            nodes = cols
        }
    end

    local tab_nodes = {}
    local ai_alert = build_ai_alert(mod)
    if ai_alert then
        tab_nodes[#tab_nodes + 1] = ai_alert
        tab_nodes[#tab_nodes + 1] = { n = G.UIT.R, config = { minh = 0.05 } }
    end

    tab_nodes[#tab_nodes + 1] = {
        n = G.UIT.R,
        config = { align = 'cm', padding = 0.05, emboss = 0.05, r = 0.1, colour = HEX('3E4C59'), minh = 3.2 },
        nodes = {
            {
                n = G.UIT.R,
                config = { align = 'cm', minh = 0.1, padding = 0.05 },
                nodes = { { n = G.UIT.T, config = { text = localize('teo_actions') or 'Actions', colour = G.C.WHITE, scale = 0.5 } } }
            },
            build_actions(mod)
        }
    }
    tab_nodes[#tab_nodes + 1] = { n = G.UIT.R, config = { minh = 0.05 } }
    tab_nodes[#tab_nodes + 1] = {
        n = G.UIT.R,
        config = { align = 'cm', padding = 0.05, emboss = 0.05, r = 0.1, colour = HEX('3E4C59') },
        nodes = {
            {
                n = G.UIT.R,
                config = { align = 'cm', minh = 1, padding = 0.1 },
                nodes = { { n = G.UIT.T, config = { text = localize('teo_optional_config') or 'Optional Config', colour = G.C.WHITE, scale = 0.5 } } }
            },
            {
                n = G.UIT.R,
                config = { align = 'cm', padding = 0.05, emboss = 0.05, r = 0.1, colour = HEX('586E82'), minw = 8.5 },
                nodes = option_rows
            }
        }
    }

    return {
        n = G.UIT.ROOT,
        config = { align = 'cm', padding = 0.05, emboss = 0.05, r = 0.1, colour = G.C.BLACK, minw = 10 },
        nodes = tab_nodes
    }
end
