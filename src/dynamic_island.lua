local TEO_ISLAND = {
    w = 0,
    h = 0,
    a = 0,
    tw = 0,
    th = 0,
    ta = 0,
    expand = 0,
    target_expand = 0,
    progress = 0,
    marquee = 0,
    phase = 'idle',
    auto_expand_until = 0,
    last_started_at = nil,
    last_finished_at = nil,
    last_mod_id = nil,
    hover = false,
    fallback_font = nil
}

local COMPACT_W = 292
local COMPACT_H = 54
local EXPANDED_W = 456
local EXPANDED_H = 122
local TOP_MARGIN = 16
local DONE_HOLD = 2.4
local AUTO_EXPAND = 2.4
local MARQUEE_SPEED = 0.55

local FONT_SMALL = 16
local FONT_TITLE = 18
local FONT_DETAIL = 15

local COL_BG = { 0.04, 0.045, 0.058, 0.55 }
local COL_TEXT = { 0.97, 0.98, 0.99, 1 }
local COL_MUTED = { 0.72, 0.76, 0.82, 1 }
local COL_IDLE = { 0.58, 0.63, 0.71, 1 }
local COL_RUN = { 0.40, 0.88, 0.74, 1 }
local COL_CARD = { 0.42, 0.72, 0.98, 1 }
local COL_DONE = { 0.55, 0.90, 0.54, 1 }
local COL_ERR = { 0.96, 0.50, 0.46, 1 }

local function reduced_motion()
    return G and G.SETTINGS and G.SETTINGS.reduced_motion
end

local function now()
    return G and G.TIMERS and G.TIMERS.REAL or os.time()
end

local function L(key, fallback)
    if not localize then return fallback end
    local text = localize(key)
    if type(text) ~= 'string' or text == '' or text == key then
        return fallback
    end
    return text
end

local function fmt(template, ...)
    local ok, out = pcall(string.format, template, ...)
    if ok then return out end
    return template
end

local function island_visible()
    local mod = TEO_get_mod and TEO_get_mod() or (SMODS and SMODS.current_mod)
    if not mod or not mod.config then return false end
    if mod.config.disable_dynamic_island then return false end
    return mod.config.enable_ai_translation ~= false
end

local function get_font()
    local font = G and G.LANG and G.LANG.font and G.LANG.font.FONT
    if font then return font end
    if not TEO_ISLAND.fallback_font and love and love.graphics and love.graphics.newFont then
        TEO_ISLAND.fallback_font = love.graphics.newFont(16)
    end
    return TEO_ISLAND.fallback_font
end

local function text_width(text, size)
    local font = get_font()
    if not font then return 0 end
    return font:getWidth(text) * (size / math.max(1, font:getHeight()))
end

local function draw_text(text, x, y, size, colour, align)
    local font = get_font()
    if not font then return 0 end

    local scale = size / math.max(1, font:getHeight())
    local w = font:getWidth(text) * scale
    if align == 'right' then
        x = x - w
    elseif align == 'center' then
        x = x - w * 0.5
    end

    love.graphics.setFont(font)
    love.graphics.setColor(colour[1], colour[2], colour[3], colour[4] or 1)
    love.graphics.print(text, math.floor(x), math.floor(y), 0, scale, scale)
    return w
end

local function draw_text_centered_y(text, x, cy, size, colour, align)
    local font = get_font()
    if not font then return 0 end
    local scale = size / math.max(1, font:getHeight())
    local h = font:getHeight() * scale
    return draw_text(text, x, cy - h * 0.5, size, colour, align)
end

local function fade(colour, alpha)
    return { colour[1], colour[2], colour[3], (colour[4] or 1) * alpha }
end

local function set_colour(colour, alpha)
    love.graphics.setColor(colour[1], colour[2], colour[3], (colour[4] or 1) * alpha)
end

local function current_state()
    local progress = TEO_misc_get_progress and TEO_misc_get_progress() or nil
    local stats = TEO_get_ai_queue_stats and TEO_get_ai_queue_stats() or nil
    local card = TEO_get_card_activity and TEO_get_card_activity() or nil

    local running = progress and progress.running or false
    local finished_at = progress and progress.finished_at
    local fresh = finished_at and (now() - finished_at) < DONE_HOLD
    local card_active = card and (card.pending > 0 or card.inflight > 0)

    local phase = 'idle'
    if running then
        phase = 'running'
    elseif card_active then
        phase = 'card'
    elseif fresh then
        phase = 'done'
    end

    return progress, stats, card, phase
end

local function phase_colour(phase, progress)
    if phase == 'running' then return COL_RUN end
    if phase == 'card' then return COL_CARD end
    if phase == 'done' then
        return (progress and progress.failed > 0) and COL_ERR or COL_DONE
    end
    return COL_IDLE
end

local function island_rect()
    local sw = love.graphics.getWidth()
    return (sw - TEO_ISLAND.w) * 0.5, TOP_MARGIN
end

local function update(dt)
    local progress, stats, card, phase = current_state()

    local started_at = progress and progress.started_at
    if started_at and started_at ~= TEO_ISLAND.last_started_at then
        TEO_ISLAND.last_started_at = started_at
        TEO_ISLAND.last_mod_id = progress.mod_id
        TEO_ISLAND.auto_expand_until = now() + AUTO_EXPAND
    end

    local finished_at = progress and progress.finished_at
    if finished_at and finished_at ~= TEO_ISLAND.last_finished_at then
        TEO_ISLAND.last_finished_at = finished_at
        TEO_ISLAND.auto_expand_until = 0
    end

    local visible = island_visible() and phase ~= 'idle'
    if visible then
        TEO_ISLAND.phase = phase
    end
    local expanded = TEO_ISLAND.hover or (now() < TEO_ISLAND.auto_expand_until)

    TEO_ISLAND.tw = visible and (expanded and EXPANDED_W or COMPACT_W) or 0
    TEO_ISLAND.th = visible and (expanded and EXPANDED_H or COMPACT_H) or 0
    TEO_ISLAND.ta = visible and 1 or 0

    local k = reduced_motion() and 1 or (1 - math.exp(-11 * dt))
    TEO_ISLAND.w = TEO_ISLAND.w + (TEO_ISLAND.tw - TEO_ISLAND.w) * k
    TEO_ISLAND.h = TEO_ISLAND.h + (TEO_ISLAND.th - TEO_ISLAND.h) * k
    TEO_ISLAND.a = TEO_ISLAND.a + (TEO_ISLAND.ta - TEO_ISLAND.a) * k

    local target_expand = expanded and 1 or 0
    TEO_ISLAND.expand = TEO_ISLAND.expand + (target_expand - TEO_ISLAND.expand) * k

    local total = progress and progress.total or 0
    local done = progress and progress.done or 0
    local ratio = 0
    if phase == 'running' then
        ratio = total > 0 and (done / total) or 0
    elseif phase == 'done' then
        ratio = total > 0 and (done / total) or 1
    end
    TEO_ISLAND.progress = TEO_ISLAND.progress + (ratio - TEO_ISLAND.progress) * (reduced_motion() and 1 or
        (1 - math.exp(-6 * dt)))

    if phase == 'card' and not reduced_motion() then
        TEO_ISLAND.marquee = (TEO_ISLAND.marquee + dt * MARQUEE_SPEED) % 1
    end

    if TEO_ISLAND.w > 1 and TEO_ISLAND.a > 0.01 then
        local x, y = island_rect()
        local mx, my = love.mouse.getPosition()
        TEO_ISLAND.hover = mx >= x and mx <= x + TEO_ISLAND.w and my >= y and my <= y + TEO_ISLAND.h
    else
        TEO_ISLAND.hover = false
    end
end

local function draw_pill(x, y, w, h, alpha)
    love.graphics.setColor(0, 0, 0, 0.22 * alpha)
    love.graphics.rectangle('fill', x + 1, y + 3, w, h, h * 0.5, h * 0.5)

    set_colour(COL_BG, alpha)
    love.graphics.rectangle('fill', x, y, w, h, h * 0.5, h * 0.5)

    love.graphics.setColor(1, 1, 1, 0.14 * alpha)
    love.graphics.setLineWidth(1)
    love.graphics.rectangle('line', x, y, w, h, h * 0.5, h * 0.5)
end

local function draw_progress(x, y, w, h, ratio, colour, alpha, indeterminate)
    love.graphics.setColor(1, 1, 1, 0.12 * alpha)
    love.graphics.rectangle('fill', x, y, w, h, h * 0.5, h * 0.5)

    if indeterminate then
        local seg = w * 0.32
        local travel = math.max(0, w - seg)
        local pos = travel * TEO_ISLAND.marquee
        set_colour(colour, alpha * 0.92)
        love.graphics.rectangle('fill', x + pos, y, seg, h, h * 0.5, h * 0.5)
        return
    end

    local filled = math.max(0, math.min(1, ratio)) * w
    if filled > 1 then
        set_colour(colour, alpha)
        love.graphics.rectangle('fill', x, y, filled, h, h * 0.5, h * 0.5)
    end
end

local function draw_dot(cx, cy, radius, colour, alpha, idle)
    local pulse = idle and 1 or (reduced_motion() and 1 or (0.72 + 0.28 * math.sin(now() * 4.2)))
    set_colour(colour, alpha * 0.25 * pulse)
    love.graphics.circle('fill', cx, cy, radius * 2.1)
    set_colour(colour, alpha)
    love.graphics.circle('fill', cx, cy, radius)
end

local function compact_labels(phase, progress, stats, card)
    if phase == 'running' then
        local counter = progress.total > 0 and ('%d/%d'):format(progress.done, progress.total) or ''
        return L('teo_island_running', '后台翻译'), counter
    end
    if phase == 'card' then
        return L('teo_island_cards', '卡牌翻译'),
            fmt(L('teo_island_cards_count', '%d 张'), card and card.pending or 0)
    end
    if phase == 'done' then
        return L('teo_island_done', '翻译完成'), ('%d/%d'):format(progress.done, progress.total)
    end
    local queued = stats and (stats.queued + stats.inflight) or 0
    return L('teo_island_idle', '翻译就绪'), fmt(L('teo_island_queue', '队列 %d'), queued)
end

local function draw_compact(x, y, w, h, alpha, progress, stats, card, phase)
    local cy = y + 23
    local colour = phase_colour(phase, progress)
    local label, counter = compact_labels(phase, progress, stats, card)

    draw_dot(x + 25, cy, 5.5, colour, alpha, phase == 'idle')
    draw_text_centered_y(label, x + 42, cy, FONT_SMALL, fade(COL_TEXT, alpha))
    draw_text_centered_y(counter, x + w - 24, cy, FONT_SMALL, fade(COL_MUTED, alpha), 'right')

    draw_progress(x + 24, y + h - 16, w - 48, 4, TEO_ISLAND.progress, colour, alpha, phase == 'card')
end

local function expanded_detail(phase, progress, stats, card)
    local parts = {}
    if phase == 'card' and card then
        parts[#parts + 1] = fmt(L('teo_island_session', '会话已译 %d 张'), card.completed)
        if stats then
            parts[#parts + 1] = fmt(L('teo_island_concurrency', '并发 %d/%d'), stats.inflight, stats.max_concurrent)
            parts[#parts + 1] = fmt(L('teo_island_queue', '队列 %d'), stats.queued)
        end
        return table.concat(parts, '   ·   ')
    end

    if stats then
        parts[#parts + 1] = fmt(L('teo_island_queue', '队列 %d'), stats.queued + stats.inflight)
        parts[#parts + 1] = fmt(L('teo_island_concurrency', '并发 %d/%d'), stats.inflight, stats.max_concurrent)
        parts[#parts + 1] = fmt(L('teo_island_requests', '累计请求 %d'), stats.completed + stats.failed)
    end
    if phase ~= 'idle' and progress then
        if progress.failed > 0 then
            parts[#parts + 1] = fmt(L('teo_island_failed', '失败 %d'), progress.failed)
        end
        if progress.last_error and progress.failed > 0 then
            parts[#parts + 1] = tostring(progress.last_error):sub(1, 26)
        end
    end
    return table.concat(parts, '   ·   ')
end

local function draw_expanded(x, y, w, h, alpha, progress, stats, card, phase)
    local colour = phase_colour(phase, progress)
    local title, subtitle, counter

    if phase == 'running' then
        title = L('teo_island_running', '后台翻译')
        subtitle = '· ' .. tostring(progress.mod_id or '')
        counter = ('%d/%d'):format(progress.done, progress.total)
    elseif phase == 'card' then
        title = L('teo_island_cards', '卡牌翻译')
        subtitle = '· ' .. fmt(L('teo_island_cards_active', '%d 张进行中'), (card and card.pending) or 0)
        counter = ''
    elseif phase == 'done' then
        title = L('teo_island_done', '翻译完成')
        subtitle = '· ' .. tostring(progress.mod_id or '')
        counter = ('%d/%d'):format(progress.done, progress.total)
    else
        title = L('teo_island_idle', '翻译就绪')
        subtitle = '· ' .. L('teo_island_free', '空闲')
        counter = ''
    end

    draw_dot(x + 27, y + 33, 6, colour, alpha, phase == 'idle')
    draw_text_centered_y(title, x + 46, y + 33, FONT_TITLE, fade(COL_TEXT, alpha))
    local title_w = text_width(title, FONT_TITLE)
    draw_text_centered_y(subtitle, x + 46 + title_w + 10, y + 33, FONT_SMALL, fade(COL_MUTED, alpha))

    if counter ~= '' then
        draw_text_centered_y(counter, x + w - 26, y + 33, FONT_TITLE, fade(COL_TEXT, alpha), 'right')
    end

    draw_progress(x + 27, y + 58, w - 54, 6, TEO_ISLAND.progress, colour, alpha, phase == 'card')

    draw_text_centered_y(expanded_detail(phase, progress, stats, card), x + 27, y + 92, FONT_DETAIL,
        fade(COL_MUTED, alpha))
end

local function draw()
    if not love or not love.graphics then return end
    if TEO_ISLAND.a <= 0.01 or TEO_ISLAND.w <= 1 then return end
    if not G or not G.STAGE then return end
    if G.SPLASH_SCREEN or G.OVERLAY_TUTORIAL then return end

    local progress, stats, card = current_state()
    if not progress then return end
    local phase = TEO_ISLAND.phase

    local alpha = TEO_ISLAND.a
    local x, y = island_rect()
    local w, h = TEO_ISLAND.w, TEO_ISLAND.h

    love.graphics.push('all')
    love.graphics.origin()
    love.graphics.setScissor()

    draw_pill(x, y, w, h, alpha)

    local expand = TEO_ISLAND.expand
    if expand > 0.55 then
        draw_expanded(x, y, w, h, alpha * math.min(1, (expand - 0.55) / 0.45), progress, stats, card, phase)
    else
        draw_compact(x, y, w, h, alpha * math.min(1, (0.55 - expand) / 0.45), progress, stats, card, phase)
    end

    love.graphics.pop()
end

local function hook()
    if not Game or not Game.draw or TEO_ISLAND.hooked then return end
    TEO_ISLAND.hooked = true
    TEO_ISLAND.draw_ref = Game.draw

    Game.draw = function(self)
        local result = TEO_ISLAND.draw_ref(self)
        local ok, err = pcall(function()
            local dt = G and G.real_dt or (love and love.timer and love.timer.getDelta and love.timer.getDelta()) or
                1 / 60
            update(dt)
            draw()
        end)
        if not ok and TEO_dbg_print then
            TEO_dbg_print('[TEOcean Island] 绘制异常:', tostring(err))
        end
        return result
    end
end

hook()
