-- Run from the mod root: lua tests/translation.lua <path-to-smods> [path-to-Balatro-or-Lovely-dump] [base-game-for-dump] [Prism]
-- Real provider/JSON and mod hooks, but no network, game save or disk cache writes.
if arg[2] then
    dofile(arg[2] .. '/functions/misc_functions.lua')
    -- A Lovely dump only includes patched files, so Object may live in the base game.
    local object = loadfile((arg[3] or arg[2]) .. '/engine/object.lua')
    if object then object() else Object = {extend = function() return {} end} end
    dofile(arg[2] .. '/engine/node.lua')
end
JSON = arg[1] and dofile(arg[1] .. '/libs/json/json.lua') or require('json')
local files, requests, events = {}, {}, {}
local cache_path, writes = 'teo/impl/ai/demo/zh_CN.lua', 0
files[cache_path] = [[return {descriptions = {Joker = {
    legacy = {__teo_shape = 'tree', __teo_content = {name = '缓存', text = {'旧译文'}}},
    boxes = {__teo_shape = 'tree', __teo_content = {name = '坏缓存', text = {'错误的单框'}}},
    split = {name = '错位缓存', text = {'合并的效果', '限制', '合并的状态'}},
    flat_cache = {name = '旧分框', text = {'效果一', '效果二', '限制', '状态一', '状态二'}},
}}}]]
local mod = {id = 'demo', path = 'demo/'}
TEO = {path = 'teo/', config = {enable_ai_translation = true,
    api_format = 'index', api_model = 'test', api_url = 'https://example.invalid/v1'}}
local last_request
SMODS = {current_mod = TEO, mod_list = {mod}, Centers = {}, https = {
    asyncRequest = function(_, options, callback)
        last_request = JSON.decode(options.data).messages[1].content
        requests[#requests + 1] = callback
    end
}}
NFS = {
    getInfo = function(path) return files[path] and {type = 'file'} end,
    read = function(path) return files[path] end,
    write = function(path, body)
        if path == cache_path then writes = writes + 1 end
        files[path] = body; return true
    end,
    remove = function(path) files[path] = nil; return true end,
    createDirectory = function() return true end,
}
local loc = {descriptions = {Joker = {}, Blind = {}, Other = {}, Back = {}}, misc = {}}
G = {SETTINGS = {language = 'zh_CN'}, FUNCS = {}, TIMERS = {REAL = 0}, localization = loc,
    CONTROLLER = {hovering = {}}, UIDEF = {card_h_popup_teo_ref = true,
        card_h_popup = function(card) return card.ability_UIBox_table end},
    E_MANAGER = {add_event = function(_, e) events[#events + 1] = e end}}
function Event(e) return e end
SMODS.collection_pool = function(pool) return pool end
localize = localize or function(args) return loc.descriptions[args.set][args.key].name end
G.FUNCS.change_viewed_back = function(args)
    local back = G.P_CENTER_POOLS.Back[args.to_key]
    G.GAME = {viewed_back = {effect = {center = back}, name = back.key, loc_name = back.key}}
end
G.FUNCS.RUN_SETUP_check_back = function(e)
    local back = G.GAME.viewed_back
    if e.config.id ~= back.name then
        e.config.id, e.name = back.name, back.loc_name
        e.line = loc.descriptions.Back[back.effect.center.key].text_parsed[1]
    end
end
Game = {update = function() end}
local function tick(dt)
    G.TIMERS.REAL = G.TIMERS.REAL + dt
    local ready = events
    events = {}
    for _, event in ipairs(ready) do event.func() end
    Game:update(dt)
end
local function reply(content, code)
    local callback = assert(table.remove(requests, 1), 'missing request')
    if type(content) == 'table' then content = JSON.encode(content) end
    callback(code or 200, JSON.encode({choices = {{message = {content = content}}}}))
    return callback
end
loc_parse_string = loc_parse_string or function(line) return {line} end
local function parsed(actual, expected)
    assert(TEO_deep_equal(actual, loc_parse_string(expected)), 'stale parsed text: ' .. expected)
end
function generate_card_ui(center, ui)
    ui = ui or {}
    local rows = loc.descriptions[TEO_resolve_actual_loc_set_key(center.set)][center.key].text_parsed
    ui[center.key] = center.layout and center.layout(rows) or rows[1]
    if center.extra then generate_card_ui(center.extra, ui) end
    return ui
end
function create_UIBox_blind_popup(blind, discovered, vars)
    return {line = loc.descriptions.Blind[blind.key].text_parsed[1], discovered = discovered, vars = vars}
end
function UIBox(args)
    return {ui = args.definition, UIRoot = {children = {}}, states = {collide = {}, drag = {}}, remove = function() end}
end
Node = Node or {hover = function(target)
    assert(not target.children.h_popup)
    target.children.h_popup = {remove = function() end, ui = target.config.h_popup}
end}
for _, name in ipairs({'utils', 'localization', 'ai_provider_adapter', 'original_translation',
        'ai_manager', 'misc_translation', 'ai_translation'}) do
    dofile('src/' .. name .. '.lua')
end

-- The configured glossary must reach every supported provider, not only Index-Translate.
do
    local glossary = [[Flush:同花；Joker:小丑牌
Straight -> 顺子]]
    local configs = {
        {format = 'openai', key = 'test-key', url = 'https://example.invalid/v1/chat/completions'},
        {format = 'claude', key = 'test-key', url = 'https://example.invalid/v1/messages'},
        {format = 'gemini', key = 'test-key', url = 'https://example.invalid/v1beta'},
        {format = 'index', key = '', url = 'https://index-translate.example/v1'},
    }
    for _, item in ipairs(configs) do
        local request = assert(TEO_build_ai_request({
            api_url = item.url, api_model = 'test-model', api_key = item.key,
            api_format = item.format, glossary = glossary,
        }, '基础翻译规则', '{"text":"Flush"}'))
        local content
        if item.format == 'claude' then
            content = request.body.system
        elseif item.format == 'gemini' then
            content = request.body.systemInstruction.parts[1].text
        else
            content = request.body.messages[1].content
        end
        assert(content:find('【用户指定术语表】', 1, true), item.format .. ' glossary marker missing')
        assert(content:find('Flush→同花', 1, true), item.format .. ' Flush term missing')
        assert(content:find('Joker→小丑牌', 1, true), item.format .. ' Joker term missing')
        assert(content:find('Straight→顺子', 1, true), item.format .. ' newline term missing')
    end
end
local function center(key, set)
    local data = {name = key, text = {'Original'}, name_parsed = {loc_parse_string(key)},
        text_parsed = {loc_parse_string('Original')}}
    local c = {mod = mod, key = key, set = set or 'Joker', loc_txt = data}
    SMODS.Centers[key], loc.descriptions[c.set][key] = c, data
    return c
end
local function hover(c)
    local target = {config = {center = c, h_popup_config = {}}, children = {},
        generate_UIBox_ability_table = function() return generate_card_ui(c) end,
        align_h_popup = function() return {} end}
    G.CONTROLLER.hovering.target = target
    target.ability_UIBox_table = target:generate_UIBox_ability_table()
    target.config.h_popup = G.UIDEF.card_h_popup(target)
    Node.hover(target)
    return target
end

-- A JSON field containing newline-separated text is normalized to rows.
do
    local multiline = center('multiline')
    multiline.loc_txt.text = {'First row', 'Second row'}
    multiline.loc_txt.text_parsed = {loc_parse_string('First row'), loc_parse_string('Second row')}
    hover(multiline); tick(0.4)
    reply({name = '多行', text = [[第一行
第二行]]}); tick(0.2)
    parsed(loc.descriptions.Joker.multiline.text_parsed[1], '第一行')
    parsed(loc.descriptions.Joker.multiline.text_parsed[2], '第二行')
end

-- Failures must release every card in the batch, including after the last HTTP retry.
local a, b = center('a'), center('b')
hover(a); hover(b); tick(0.4)
assert(#requests == 1, 'parsed metadata must not force separate tree requests')
reply('busy', 503); reply('busy', 503)
assert(TEO_get_card_activity().pending == 0, 'failed batch stuck pending')

-- The engine can clear its event queue or pause during a hover. A nested tooltip
-- shares the parent's UI table; its result must also refresh the parent.
a.extra = b
local writes_before_batch = writes
local card = hover(a)
events = {}; G.SETTINGS.paused = true; tick(0.4)
reply({cards = {'#NAME#\n甲\n#DESC#\n甲说明', '#NAME#\n乙\n#DESC#\n乙说明'}})
events = {}; tick(0.2)
parsed(card.children.h_popup.ui.a, '甲说明'); parsed(card.children.h_popup.ui.b, '乙说明')
assert(writes - writes_before_batch == 1, 'one batch should write each mod cache once')
assert(TEO_get_last_hovered_translation_target().card_key == 'a')
if arg[2] then
    assert(localize({type = 'raw_descriptions', set = 'Joker', key = 'a'})[1] == '甲说明')
end
local original = card.children.h_popup
local c = center('c')
generate_card_ui(c); tick(0.4); reply({name = '丙', text = '丙说明'}); tick(0.2)
assert(card.children.h_popup == original, 'unrelated completion rebuilt popup')
parsed(loc.descriptions.Joker.c.text_parsed[1], '丙说明')

local blind = center('blind', 'Blind')
local sprite = {config = {blind = blind, h_popup_config = {}}, children = {}}
G.CONTROLLER.hovering.target = sprite
sprite.config.h_popup = create_UIBox_blind_popup(blind, true, {42})
Node.hover(sprite); tick(0.4); reply({name = '盲注', text = {'盲注说明'}}); tick(0.2)
parsed(sprite.children.h_popup.ui.line, '盲注说明')
assert(sprite.children.h_popup.ui.discovered and sprite.children.h_popup.ui.vars[1] == 42)
assert(not TEO_localization_backup.demo, 'AI overwrote manual runtime patch snapshot')

-- Cache replay must repair stale parsed fields, even when the raw value already matches.
loc.descriptions.Joker.c.text_parsed = {loc_parse_string('Original')}
parsed(hover(c).children.h_popup.ui.c, '丙说明')
assert(#requests == 0)

-- A human translation installed during the request always wins.
local d = center('d'); hover(d); tick(0.4)
loc.descriptions.Joker.d = {name = '人工', text = {'人工说明'}}
reply({name = '机器', text = {'机器说明'}}); tick(0.2)
parsed(loc.descriptions.Joker.d.text_parsed[1], '人工说明')
assert(not TEO_get_ai_card_translation('demo', 'Joker', 'd'))

-- Old cache shape flags are only hints. A single line cannot fill two boxes.
local legacy = center('legacy')
legacy.loc_txt = {default = legacy.loc_txt}
local cached_card = hover(legacy)
local cached_popup = cached_card.children.h_popup
parsed(cached_popup.ui.legacy, '旧译文')
tick(0.2); assert(cached_card.children.h_popup == cached_popup)
assert(#requests == 0)
local boxes = center('boxes')
boxes.loc_txt.text = {{'A', 'B'}, {'{C:red}#1#{}'}}
boxes.loc_txt.name = {'Two', 'Lines'}
boxes.loc_txt.unlock = {'Locked'}
local box_card = hover(boxes)
reply({name = {'多行', '名称'}, text = {{'第一行', '第二行'}, {'{C:red}#1#{}'}}, unlock = '解锁'})
tick(0.2)
parsed(box_card.children.h_popup.ui.boxes[2], '第二行')
parsed(loc.descriptions.Joker.boxes.text_parsed[2][1], '{C:red}#1#{}')
parsed(loc.descriptions.Joker.boxes.unlock_parsed[1], '解锁')
parsed(loc.descriptions.Joker.boxes.name_parsed[2], '名称')

-- One popup can split a flat list by row index, or use SMODS' nested boxes.
do
    local source = {'On a Flush', 'Gain +#1# Mult', 'Max #2# per round', 'Triggered #3# times', 'Current +#4# Mult'}
    local translated = {'每次打出同花时', '获得 +#1# 倍率', '每回合最多触发 #2# 次', '本回合已触发 #3# 次', '当前 +#4# 倍率'}
    local function split(rows) return {{rows[1], rows[2]}, {rows[3]}, {rows[4], rows[5]}} end
    local function check(groups, lines)
        assert(#groups == 3 and #groups[1] == 2 and #groups[2] == 1 and #groups[3] == 2, 'missing popup rows')
        for i, box in ipairs(split(lines)) do
            for j, line in ipairs(box) do parsed(groups[i][j], line) end
        end
    end
    local c = center('split')
    c.layout, c.loc_txt.text, c.loc_txt.text_parsed = split, source, {}
    for i, line in ipairs(source) do c.loc_txt.text_parsed[i] = loc_parse_string(line) end
    local target = hover(c); tick(0.4)
    check(target.children.h_popup.ui.split, source)
    assert(#requests == 1 and last_request:find('<|TEO5|>', 1, true))
    -- Even a reordered response with two rows in one string can retain all five IDs.
    reply({name = '乘风破浪', text = {'<|TEO3|> '..translated[3], '<|TEO1|> '..translated[1]..' <|TEO2|> '..translated[2],
        '<|TEO5|> '..translated[5], '<|TEO4|> '..translated[4]}}); tick(0.2)
    check(target.children.h_popup.ui.split, translated)
    check(hover(c).children.h_popup.ui.split, translated)
    assert(TEO_deep_equal(TEO_get_ai_card_translation('demo', 'Joker', 'split').text, translated))
    assert(#requests == 0 and not files[cache_path]:find('<|TEO', 1, true))
    G.SETTINGS.language = 'en-us'
    assert(not TEO_get_ai_card_translation('demo', 'Joker', 'split', c.loc_txt))
    G.SETTINGS.language = 'zh_CN'
    local disk_cache = TEO_get_ai_card_translation('demo', 'Joker', 'split', c.loc_txt)
    assert(TEO_deep_equal(disk_cache.text, translated))

    local nested = center('nested')
    nested.loc_txt.text = split(source)
    nested.loc_txt.custom = {preserved_metadata = true}
    hover(nested)
    assert(last_request:find('<|TEO5|>', 1, true))
    reply({name = '乘风破浪', text = translated}); tick(0.2)
    check(loc.descriptions.Joker.nested.text_parsed, translated)
    if arg[3] and arg[3] ~= arg[2] then
        -- Real Lovely-patched localize, substituting only the final graphical conversion.
        SMODS.localize_box = function(line) return line end
        local ui = {main = {}, info = {}}
        localize{type = 'descriptions', set = 'Joker', key = 'nested', AUT = ui, nodes = ui.main,
            vars = {box_colours = {'white', 'gold', 'green'}}}
        check({ui.main, ui.multi_box[1], ui.multi_box[2]}, translated)
        assert(ui.main.main_box_flag and ui.box_colours[3] == 'green')
        local info = {main = {}, info = {{}}}
        localize{type = 'descriptions', set = 'Joker', key = 'nested', AUT = info, nodes = info.info[1], vars = {}}
        check(split(info.info[1]), translated)
        SMODS.localize_box = nil
    end
    local old = center('flat_cache')
    old.loc_txt.text = split({'A', 'B', 'C', 'D', 'E'})
    hover(old); tick(0.4)
    check(loc.descriptions.Joker.flat_cache.text_parsed, {'效果一', '效果二', '限制', '状态一', '状态二'})
    assert(#requests == 0)

    -- A mod can regroup the source after loading it. Keep its live box boundaries on cache hits too.
    local regroup = center('regroup')
    regroup.loc_txt.text = source
    loc.descriptions.Joker.regroup = {name = regroup.key, text = split(source), text_parsed = split(c.loc_txt.text_parsed)}
    hover(regroup); tick(0.4); reply({name = '乘风破浪', text = translated}); tick(0.2)
    check(loc.descriptions.Joker.regroup.text_parsed, translated)
    hover(regroup); tick(0.4)
    check(loc.descriptions.Joker.regroup.text_parsed, translated)
    assert(#requests == 0)

    -- Bad rows retry once. Duplicate IDs and a variable moved into the wrong box
    -- must leave the previous popup intact, release pending state and skip caching.
    local damaged = center('damaged')
    damaged.loc_txt.text = split(source)
    local visible = hover(damaged).children.h_popup
    reply({name = '错误', text = {'<|TEO?|> 非法标记'}})
    assert(#requests == 1 and TEO_get_card_activity().pending == 1)
    reply({name = '错误', text = {'<|TEO1|> 效果', '<|TEO1|> 重复'}}); tick(0.2)
    assert(not TEO_get_ai_card_translation('demo', 'Joker', 'damaged'))
    assert(G.CONTROLLER.hovering.target.children.h_popup == visible)
    assert(#requests == 0 and TEO_get_card_activity().pending == 0)
    hover(damaged); reply({name = '恢复', text = table.concat(translated, '\n')}); tick(0.2)
    check(loc.descriptions.Joker.damaged.text_parsed, translated)

    -- Too few rows also prompts one tagged per-card retry.
    local compact = center('compact')
    compact.loc_txt.text = split(source)
    hover(compact)
    reply({name = '压缩', text = {translated[1] .. translated[2], translated[3], translated[4] .. translated[5]}})
    assert(#requests == 1 and TEO_get_card_activity().pending == 1)
    assert(last_request:find('TEO 行号', 1, true))
    reply({name = '恢复', text = split(translated)}); tick(0.2)
    check(loc.descriptions.Joker.compact.text_parsed, translated)

    -- One failed layout cannot delay the other cards in a batch or cause a batch retry.
    local batch_card, spacer = center('batch_rows'), center('spacer')
    batch_card.loc_txt.text, spacer.loc_txt.text = source, {'First', '', 'Last'}
    hover(batch_card); hover(spacer); tick(0.4)
    assert(#requests == 1 and last_request:find('<|TEO5|>', 1, true))
    reply({cards = {'#NAME# 缺行 #DESC# 只剩一行', '#NAME# 间隔 #DESC# <|TEO3|> 末行\n<|TEO1|> 首行'}})
    assert(#requests == 1 and TEO_get_card_activity().pending == 1)
    assert(not TEO_get_ai_card_translation('demo', 'Joker', 'batch_rows'))
    local lines = loc.descriptions.Joker.spacer.text_parsed
    parsed(lines[1], '首行'); parsed(lines[2], ' '); parsed(lines[3], '末行')
    reply({name = '乘风破浪', text = split(translated)}); tick(0.2)
    check(split(loc.descriptions.Joker.batch_rows.text_parsed), translated)
    assert(#requests == 0 and TEO_get_card_activity().pending == 0)

    -- Human translations keep their own grouping even when it differs from the source.
    loc.descriptions.Joker.regroup = {name = '人工', text = {{'简写'}, {'调整分区'}}}
    hover(regroup); tick(0.4)
    parsed(loc.descriptions.Joker.regroup.text_parsed[2][1], '调整分区')
    assert(#requests == 0)
end

-- A missing unlock field should keep the game's condition without hiding valid text.
local unlocked = center('unlocked')
unlocked.loc_txt.unlock = {'Win #1# rounds'}
hover(unlocked); reply({name = '已解锁', text = {'有效说明'}}); tick(0.2)
parsed(loc.descriptions.Joker.unlocked.text_parsed[1], '有效说明')
parsed(loc.descriptions.Joker.unlocked.unlock_parsed[1], 'Win #1# rounds')

-- An in-place manual change after a cache hit invalidates AI ownership.
loc.descriptions.Joker.legacy.text[1] = '人工修订'
parsed(hover(legacy).children.h_popup.ui.legacy, '人工修订')

-- One broken batch element retries alone; text-only entries must not lose their first line.
local x, y = center('x'), center('y')
x.loc_txt.name = nil
hover(x); hover(y); tick(0.4)
reply({cards = {'#DESC#\n第一行\n第二行', {unexpected = 'bad'}}})
assert(#requests == 1 and TEO_get_card_activity().pending == 1)
parsed(loc.descriptions.Joker.x.text_parsed[1], '第一行')
reply({name = '重试', text = {'成功'}}); tick(0.2)
parsed(G.CONTROLLER.hovering.target.children.h_popup.ui.y, '成功')

-- Expired callbacks cannot release a newer slot or overwrite a newer result.
local real_time, clock = os.time, 1000
os.time = function() return clock end
local slow = center('slow')
hover(slow); tick(0.4)
clock = clock + 181; tick(1)
assert(TEO_get_card_activity().pending == 0 and TEO_get_ai_queue_stats().inflight == 0)
hover(slow); tick(0.4)
reply({name = '过期', text = {'迟到'}})
assert(TEO_get_card_activity().pending == 1 and TEO_get_ai_queue_stats().inflight == 1)
reply({name = '有效', text = {'新结果'}}); tick(0.2)
parsed(loc.descriptions.Joker.slow.text_parsed[1], '新结果')
os.time = real_time

-- A late reply after a language change must not pollute either language's cache.
local switched = center('switched')
hover(switched); tick(0.4); G.SETTINGS.language = 'en-us'
reply({name = '跨语言', text = {'无效'}}); tick(0.2)
assert(not TEO_get_ai_card_translation('demo', 'Joker', 'a'))
assert(not files['teo/impl/ai/demo/en-us.lua'])
G.SETTINGS.language = 'zh_CN'
assert(TEO_get_ai_card_translation('demo', 'Joker', 'a').name == '甲')
assert(not TEO_get_ai_card_translation('demo', 'Joker', 'switched'))

-- The target mod can provide JSON and put a Booster's data under Other.
files['demo/localization/default.json'] = JSON.encode({descriptions = {Other = {
    pack = {name = 'Pack', text = {'Booster'}}}}})
loc.descriptions.Other.pack = {name = 'Pack', text = {'Booster'}, text_parsed = {loc_parse_string('Booster')}}
local pack = hover({key = 'pack', set = 'Booster', mod = mod})
tick(0.4); reply({name = '包', text = '补充包'}); tick(0.2)
parsed(pack.children.h_popup.ui.pack, '补充包')

-- Runtime-only entries can be translated. If a UI hook fails, retain the previous
-- popup and let the next hover display the already completed translation.
local dynamic = center('dynamic')
dynamic.loc_txt = nil
local target = hover(dynamic)
local old_popup, node_hover = target.children.h_popup, Node.hover
Node.hover = function() error('simulated UI failure') end
tick(0.4); reply({name = '动态', text = {'动态说明'}}); tick(0.2)
Node.hover = node_hover
assert(target.children.h_popup == old_popup and not TEO_suspend_ai_resolve)
parsed(hover(dynamic).children.h_popup.ui.dynamic, '动态说明')

-- Incomplete output is retryable, and a card with a broken parser cannot block siblings.
local partial = center('partial')
hover(partial); tick(0.4); reply({name = '缺描述'})
assert(not TEO_get_ai_card_translation('demo', 'Joker', 'partial'))
local sibling = center('sibling')
hover(partial); hover(sibling); tick(0.4)
local real_parser = loc_parse_string
loc_parse_string = function(line)
    if line == '坏数据' then error('simulated parser failure') end
    return real_parser(line)
end
reply({cards = {'#NAME# 条目 #DESC# 坏数据', JSON.encode({name = '另一项', text = {'独立显示'}})}})
loc_parse_string = real_parser
tick(0.2)
parsed(G.CONTROLLER.hovering.target.children.h_popup.ui.sibling, '独立显示')
assert(TEO_get_card_activity().pending == 0)
assert(not TEO_get_ai_card_translation('demo', 'Joker', 'partial'))
hover(partial); tick(0.4); reply({name = '已补全', text = {'恢复'}}); tick(0.2)
parsed(G.CONTROLLER.hovering.target.children.h_popup.ui.partial, '恢复')

G.P_CENTER_POOLS = {Back = {center('deck', 'Back')}}
G.FUNCS.change_viewed_back({to_key = 1})
local label = {config = {}}
G.FUNCS.RUN_SETUP_check_back(label)
tick(0.4); reply({name = '新牌组', text = {'牌组说明'}}); tick(0.2)
G.FUNCS.RUN_SETUP_check_back(label)
assert(label.name == '新牌组' and G.GAME.viewed_back.name == 'deck')
parsed(label.line, '牌组说明')

-- Replay the nine-card gateway failure. Only three smaller requests should be in flight.
do
    local function start_batch(prefix, n)
        for i = 1, n do hover(center(prefix .. i)) end
        tick(0.4); assert(#requests == 1)
    end
    local function gateway()
        local callback = assert(table.remove(requests, 1))
        callback(504, '<html>Gateway timeout</html>')
    end
    local function idle()
        assert(#requests == 0 and TEO_get_card_activity().pending == 0)
    end
    local _, _, err = TEO_parse_ai_response('openai', 504, '<html>Gateway timeout</html>')
    assert(err:find('HTTP 504', 1, true))
    start_batch('gateway', 9)
    gateway(); assert(#requests == 1); gateway(); assert(#requests == 3)
    for i = 1, 9, 3 do
        local cards = {}
        for j = i, i+2 do cards[#cards+1] = '#NAME# 测试 #DESC# 译文' .. j end
        local encoded = JSON.encode({cards=cards})
        reply(i == 1 and ('```JSON\n' .. encoded .. '\n```') or JSON.encode(encoded))
    end
    idle(); tick(0.2)
    for i = 1, 9 do parsed(loc.descriptions.Joker['gateway' .. i].text_parsed[1], '译文' .. i) end
    start_batch('persistent', 6)
    for i = 1, 8 do gateway() end
    idle()
    -- Local timeout follows the same split policy. The original callback is now stale.
    os.time = function() return clock end
    start_batch('stalled', 2)
    clock = clock + 181; tick(1)
    os.time = real_time
    assert(#requests == 3 and TEO_get_ai_queue_stats().inflight == 2)
    gateway(); assert(#requests == 2)
    reply({name='甲', text={'超时恢复一'}}); reply({name='乙', text={'超时恢复二'}}); idle()
    parsed(loc.descriptions.Joker.stalled1.text_parsed[1], '超时恢复一')
    start_batch('limited', 2); reply('busy', 429); reply('busy', 429); idle()
    start_batch('auth', 2); reply('denied', 401); idle()
    start_batch('changed', 2); G.SETTINGS.language = 'en-us'; gateway(); idle()
    G.SETTINGS.language = 'zh_CN'
    start_batch('disabled', 2); gateway(); TEO.config.enable_ai_translation = false; gateway(); idle()
    TEO.config.enable_ai_translation = true
    start_batch('mismatch', 2); reply({cards={'#NAME# 错位 #DESC# 不应显示'}})
    assert(#requests == 2 and loc.descriptions.Joker.mismatch1.text[1] == 'Original')
    reply({name='甲', text={'第一项'}}); reply({name='乙', text={'第二项'}}); idle()
    parsed(loc.descriptions.Joker.mismatch2.text_parsed[1], '第二项')
end

-- Exact files can be partial. Resolve each key independently without leaking across languages.
do
    files['demo/localization/zh_CN.lua'] = [[return {Joker = {exact = {name='精确', text={'首选'}}}}]]
    files['demo/localization/zh-cn.json'] = JSON.encode({descriptions = {Joker = {
        exact = {name='备用', text={'备用'}}, alias = {name='别名', text={'第一行','第二行'}},
        runtime = {name='备用', text={'备用'}}, missing = {name='仅名称'},
    }}})
    parsed(hover(center('exact')).children.h_popup.ui.exact, '首选')
    parsed(hover(center('alias')).children.h_popup.ui.alias, '第一行')
    parsed(loc.descriptions.Joker.alias.text_parsed[2], '第二行')
    assert(TEO_get_original_localization('demo', 'Joker', 'alias', true, 'display').name == '别名')
    assert(TEO_get_original_localization('demo', 'Joker', 'alias', true, 'source').name == 'alias')
    assert(not TEO_get_protected_manual_localization('demo', 'Joker', 'alias', {lang='zh_TW', include_runtime=false}))
    local c = center('runtime')
    loc.descriptions.Joker.runtime = {name='人工', text={'人工优先'}}
    parsed(hover(c).children.h_popup.ui.runtime, '人工优先')
    tick(0.4); assert(#requests == 0)
    hover(center('missing')); tick(0.4); reply({name='补全', text={'缺少描述'}}); tick(0.2)
    parsed(loc.descriptions.Joker.missing.text_parsed[1], '缺少描述')
end

-- Invalidate cached language files on timestamp/size changes or removal.
do
    local get_info, stamp, path = NFS.getInfo, 1, 'demo/localization/zh-CN.lua'
    NFS.getInfo = function(p) return files[p] and {modtime=stamp, size=#files[p]} end
    files[path] = 'return {note="A"}'
    local first = TEO_read_target_loc_file(path)
    assert(first == TEO_read_target_loc_file(path))
    stamp, files[path] = 2, 'return {note="B"}'
    assert(TEO_read_target_loc_file(path).note == 'B')
    files[path] = 'return {note="CC"}'
    assert(TEO_read_target_loc_file(path).note == 'CC')
    files[path] = nil
    assert(not TEO_read_target_loc_file(path))
    NFS.getInfo = get_info
end

-- Optional read-only replay of real Prism files through the card UI hook.
if arg[4] then
    local prism = {id = 'Prism', path = 'prism/'}
    SMODS.mod_list[#SMODS.mod_list + 1] = prism
    local function load_prism(lang)
        local path = 'localization/' .. lang .. '.lua'
        local file = assert(io.open(arg[4] .. '/' .. path, 'rb'))
        files[prism.path .. path] = file:read('*a')
        file:close()
        return assert(load(files[prism.path .. path]))().descriptions
    end
    local en, zh = load_prism('en-us'), load_prism('zh-CN')
    local get_info, read, reads = NFS.getInfo, NFS.read, 0
    NFS.getInfo = function(path) return files[path] and {modtime=1, size=#files[path]} end
    NFS.read = function(path) reads = reads + 1; return read(path) end
    local count, checked = 0, {}
    for set, entries in pairs(en) do
        for key, source in pairs(entries) do
            local expected = zh[set] and zh[set][key]
            if expected then
                local category = TEO_resolve_actual_loc_set_key(set)
                loc.descriptions[category] = loc.descriptions[category] or {}
                loc.descriptions[category][key] = TEO_deep_copy(source)
                local popup = hover({mod=prism, key=key, set=set}).children.h_popup
                local current = loc.descriptions[category][key]
                assert(TEO_deep_equal(current.name, expected.name), key)
                assert(TEO_deep_equal(current.text, expected.text), key)
                parsed(popup.ui[key], expected.text[1])
                for i, line in ipairs(expected.text) do parsed(current.text_parsed[i], line) end
                count, checked[key] = count + 1, #current.text_parsed
            end
        end
    end
    tick(0.4)
    assert(checked.m_prism_crystal == 3 and checked.j_prism_motherboard == 6)
    assert(#requests == 0 and not files['teo/impl/ai/Prism/zh_CN.lua'])
    assert(reads == 2, 'repeated file reads: ' .. reads)
    NFS.getInfo, NFS.read = get_info, read
    print('Prism entries checked:', count, 'file reads:', reads)
end

-- Parsed misc fields live in two different places in Balatro.
loc.misc = {v_dictionary = {money = 'Money'}, v_text = {label = {'Label'}},
    tutorial = {step = {'Tutorial'}}, quips = {hello = {'Hello'}},
    v_dictionary_parsed = {money = loc_parse_string('Money')}}
local batch
local translations = {Money = '金钱', Label = '标签', Tutorial = '教程', Hello = '你好'}
TEO_request_text_batch = function(texts, done)
    batch = texts
    local out = {}
    for i, text in ipairs(texts) do out[i] = assert(translations[text]) end
    done(out); return true
end
TEO_misc_translate_mod('demo')
assert(#batch == 4, 'parsed metadata sent for translation')
parsed(loc.misc.v_dictionary_parsed.money, '金钱'); parsed(loc.misc.v_text_parsed.label[1], '标签')
parsed(loc.tutorial_parsed.step[1], '教程'); parsed(loc.quips_parsed.hello[1], '你好')
if arg[2] then assert(localize({type = 'variable', key = 'money'}) == '金钱') end
loc.misc.v_dictionary_parsed.money = nil
TEO_misc_apply_cached('demo'); parsed(loc.misc.v_dictionary_parsed.money, '金钱')
TEO_misc_clear_cache('demo'); parsed(loc.misc.v_dictionary_parsed.money, 'Money')
local late
TEO_request_text_batch = function(_, done) late = done; return true end
TEO_misc_translate_mod('demo')
G.SETTINGS.language = 'en-us'; tick(0.2); late({'无效', '无效', '无效', '无效'})
assert(not TEO_misc_get_progress().running and not files['teo/impl/ai/demo/misc_en-us.lua'])
parsed(loc.misc.v_dictionary_parsed.money, 'Money')
assert(#requests == 0 and TEO_get_card_activity().pending == 0)
print('Translation regression checks passed')
