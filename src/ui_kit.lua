TEO_UI = TEO_UI or {}
local KIT = TEO_UI

local function hex(s)
    if HEX then return HEX(s) end
    return { 0.5, 0.5, 0.5, 1 }
end

local C = {
    warn_bg = hex('3A2E13'),
    warn_edge = hex('C9922E'),
    warn_text = hex('F1D7A2'),
    error_bg = hex('3C1A18'),
    error_edge = hex('D4574E'),
    error_text = hex('F6C5BF'),
    info_bg = hex('1A2F3F'),
    info_edge = hex('3E8FB0'),
    info_text = hex('C6E4F0'),
    track = hex('12161B'),
    seg_idle = hex('2C333B'),
    seg_text = hex('C7D0D9'),
    muted = hex('96A0AC'),
    faint = hex('5C6672'),
}
KIT.colours = C

function KIT.L(key, fallback)
    if not localize then return fallback end
    local text = localize(key)
    if type(text) ~= 'string' or text == '' or text == key then
        return fallback
    end
    return text
end

local function txt(str, scale, colour, shadow)
    return {
        n = G.UIT.T,
        config = {
            text = str,
            scale = scale or 0.3,
            colour = colour or G.C.UI.TEXT_LIGHT,
            shadow = shadow
        }
    }
end
KIT.text = txt

local function chars_of(str)
    local out, i, n = {}, 1, #str
    while i <= n do
        local b = str:byte(i)
        local len = 1
        if b >= 0xF0 then
            len = 4
        elseif b >= 0xE0 then
            len = 3
        elseif b >= 0xC0 then
            len = 2
        end
        out[#out + 1] = str:sub(i, i + len - 1)
        i = i + len
    end
    return out
end

local function char_units(ch, scale)
    if #ch > 1 then return 0.62 * scale end
    return 0.31 * scale
end

function KIT.wrap(str, max_units, scale)
    str = tostring(str or '')
    if str == '' then return { '' } end
    max_units = max_units or 3
    scale = scale or 0.3

    local words = {}
    for chunk in (str .. ' '):gmatch('([^ ]*) ') do
        if chunk ~= '' then words[#words + 1] = chunk end
    end
    if #words == 0 then return { str } end

    local lines = {}
    local cur, cur_w = '', 0
    local space_w = char_units(' ', scale)

    local function flush()
        if cur ~= '' then
            lines[#lines + 1] = cur
            cur, cur_w = '', 0
        end
    end

    for _, word in ipairs(words) do
        local chars = chars_of(word)
        local word_w = 0
        for _, ch in ipairs(chars) do
            word_w = word_w + char_units(ch, scale)
        end

        if word_w > max_units then
            for _, ch in ipairs(chars) do
                local cw = char_units(ch, scale)
                if cur_w + cw > max_units and cur ~= '' then flush() end
                cur = cur .. ch
                cur_w = cur_w + cw
            end
        else
            if cur_w > 0 and cur_w + space_w + word_w > max_units then flush() end
            if cur_w > 0 then
                cur = cur .. ' '
                cur_w = cur_w + space_w
            end
            cur = cur .. word
            cur_w = cur_w + word_w
        end
    end
    flush()

    if #lines == 0 then lines[1] = str end
    return lines
end

function KIT.alert(opts)
    opts = opts or {}
    local kind = opts.kind or 'warn'
    local bg, edge, fg = C.warn_bg, C.warn_edge, C.warn_text
    if kind == 'error' then
        bg, edge, fg = C.error_bg, C.error_edge, C.error_text
    elseif kind == 'info' then
        bg, edge, fg = C.info_bg, C.info_edge, C.info_text
    end

    local text_scale = opts.text_scale or 0.28
    local lines = opts.lines
    if not lines then
        lines = KIT.wrap(opts.text or '', opts.wrap or 7.4, text_scale)
    end

    local rows = {}
    for _, line in ipairs(lines) do
        rows[#rows + 1] = {
            n = G.UIT.R,
            config = { align = 'cl', padding = 0.01 },
            nodes = { txt(line, text_scale, fg) }
        }
    end

    local nodes = {
        {
            n = G.UIT.C,
            config = { align = 'cm', minw = 0.26, maxw = 0.26, padding = 0.02 },
            nodes = { txt(opts.glyph or (kind == 'info' and 'i' or '!'), 0.34, edge, true) }
        },
        { n = G.UIT.B, config = { w = 0.08, h = 0.05 } },
        { n = G.UIT.C, config = { align = 'cl' }, nodes = rows },
    }

    if opts.action and opts.action.button and opts.action.label then
        nodes[#nodes + 1] = { n = G.UIT.B, config = { w = 0.12, h = 0.05 } }
        nodes[#nodes + 1] = {
            n = G.UIT.C,
            config = { align = 'cm' },
            nodes = {
                UIBox_button({
                    button = opts.action.button,
                    label = { opts.action.label },
                    col = true,
                    minw = opts.action.minw or 1.7,
                    minh = 0.5,
                    scale = 0.32,
                    colour = edge,
                    shadow = true
                })
            }
        }
    end

    return {
        n = G.UIT.R,
        config = {
            align = 'cm',
            padding = opts.padding or 0.07,
            r = 0.1,
            colour = bg,
            outline_colour = edge,
            outline = 1.2,
            emboss = 0.03,
            minw = opts.minw or 0
        },
        nodes = nodes
    }
end

function KIT.empty(opts)
    opts = opts or {}
    local title_scale = opts.title_scale or 0.42
    local hint_scale = opts.hint_scale or 0.28
    local wrap_w = opts.wrap or 5.6

    local nodes = {
        {
            n = G.UIT.R,
            config = { align = 'cm', padding = 0.08 },
            nodes = {
                {
                    n = G.UIT.C,
                    config = {
                        align = 'cm',
                        minw = 0.86,
                        maxw = 0.86,
                        minh = 0.86,
                        maxh = 0.86,
                        r = 0.1,
                        colour = C.track,
                        outline_colour = C.faint,
                        outline = 1.2,
                        padding = 0.05
                    },
                    nodes = { txt(opts.glyph or '?', 0.6, C.faint, true) }
                }
            }
        },
        {
            n = G.UIT.R,
            config = { align = 'cm', padding = 0.04 },
            nodes = { txt(opts.title or '', title_scale, G.C.UI.TEXT_LIGHT, true) }
        }
    }

    local hint_lines = opts.lines
    if not hint_lines and opts.text then
        hint_lines = KIT.wrap(opts.text, wrap_w, hint_scale)
    end
    for _, line in ipairs(hint_lines or {}) do
        nodes[#nodes + 1] = {
            n = G.UIT.R,
            config = { align = 'cm', padding = 0.015 },
            nodes = { txt(line, hint_scale, C.muted) }
        }
    end

    if opts.action and opts.action.button and opts.action.label then
        nodes[#nodes + 1] = {
            n = G.UIT.R,
            config = { align = 'cm', padding = 0.1 },
            nodes = {
                UIBox_button({
                    button = opts.action.button,
                    label = { opts.action.label },
                    col = true,
                    minw = opts.action.minw or 2.4,
                    minh = 0.6,
                    scale = 0.35,
                    colour = opts.action.colour or G.C.BOOSTER,
                    shadow = true
                })
            }
        }
    end

    return {
        n = G.UIT.R,
        config = { align = 'cm', padding = opts.padding or 0.3 },
        nodes = nodes
    }
end

function KIT.segmented(opts)
    opts = opts or {}
    local cell_w = opts.cell_w or 1.75
    local cell_h = opts.cell_h or 0.52
    local text_scale = opts.text_scale or 0.34
    local active_colour = opts.active_colour or G.C.BOOSTER

    local cells = {}
    for _, item in ipairs(opts.items or {}) do
        local active = item.active == true
        local cell_button = item.button
        if active then
            cell_button = nil
        end
        cells[#cells + 1] = {
            n = G.UIT.C,
            config = {
                align = 'cm',
                minw = cell_w,
                maxw = cell_w,
                minh = cell_h,
                maxh = cell_h,
                r = 0.1,
                colour = active and active_colour or C.seg_idle,
                shadow = active,
                shadow_height = active and 0.4 or nil,
                hover = not active,
                button = cell_button,
                padding = 0.04
            },
            nodes = {
                txt(item.label or '', text_scale, active and G.C.WHITE or C.seg_text, active)
            }
        }
    end

    return {
        n = G.UIT.R,
        config = {
            align = 'cm',
            padding = 0.05,
            r = 0.1,
            colour = C.track,
            emboss = 0.03,
            minw = opts.minw or 0
        },
        nodes = cells
    }
end

function KIT.form_item(opts)
    opts = opts or {}
    local label_w = opts.label_w or 2.6
    local label_scale = opts.label_scale or 0.3
    local pad = opts.padding or 0.045

    local label_rows = {}
    for _, line in ipairs(KIT.wrap(opts.label or '', label_w - 0.1, label_scale)) do
        label_rows[#label_rows + 1] = {
            n = G.UIT.R,
            config = { align = 'cr', padding = 0.01 },
            nodes = { txt(line, label_scale, opts.label_colour or C.muted) }
        }
    end

    local input_row = { opts.input }
    if opts.trailing then
        input_row[#input_row + 1] = { n = G.UIT.B, config = { w = 0.08, h = 0.05 } }
        input_row[#input_row + 1] = opts.trailing
    end

    local control_rows = {
        {
            n = G.UIT.R,
            config = { align = 'cm', padding = 0 },
            nodes = input_row
        }
    }

    if opts.error and opts.error ~= '' then
        control_rows[#control_rows + 1] = {
            n = G.UIT.R,
            config = { align = 'cl', padding = 0.015 },
            nodes = { txt(opts.error, 0.24, C.error_edge, true) }
        }
    end

    return {
        n = G.UIT.R,
        config = { align = 'cm', padding = pad },
        nodes = {
            {
                n = G.UIT.C,
                config = { align = 'cr', minw = label_w, maxw = label_w, padding = 0.02 },
                nodes = label_rows
            },
            {
                n = G.UIT.C,
                config = { align = 'cl', padding = 0 },
                nodes = control_rows
            }
        }
    }
end

function KIT.clear_button(on_click, colour, size)
    local btn = {
        n = G.UIT.C,
        config = {
            align = 'cm',
            minw = size or 0.5,
            maxw = size or 0.5,
            minh = size or 0.5,
            maxh = size or 0.5,
            r = 0.1,
            colour = colour or C.seg_idle,
            hover = true,
            padding = 0.03
        },
        nodes = { txt('x', 0.32, G.C.WHITE, true) }
    }
    if on_click then
        btn.config.button = on_click
    end
    return btn
end

function KIT.table_header(opts)
    opts = opts or {}
    local cells = {}
    for _, cell in ipairs(opts.cells or {}) do
        cells[#cells + 1] = {
            n = G.UIT.C,
            config = {
                align = cell.align or 'cl',
                minw = cell.w,
                maxw = cell.w,
                padding = 0.04
            },
            nodes = { txt(cell.label or '', opts.text_scale or 0.24, C.faint) }
        }
    end
    return {
        n = G.UIT.R,
        config = {
            align = 'cm',
            padding = 0.05,
            r = 0.1,
            colour = C.track,
            minw = opts.minw or 0
        },
        nodes = cells
    }
end
