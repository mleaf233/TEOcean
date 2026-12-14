-- AI Manager: 负责处理 AI的 API 请求、缓存和直接Override

local TEO = SMODS.current_mod
local AI_CACHE = {} -- 内存缓存：{ [text_hash] = "Translated Text" }

local function TEO_get_ai_request_config()
    local cfg = (TEO and TEO.config) or {}
    return {
        api_url = cfg.api_url or "",
        api_model = cfg.api_model or "",
        api_key = cfg.api_key or "",
        api_format = cfg.api_format or "auto",
        temperature = cfg.ai_temperature,
        max_output_tokens = cfg.ai_max_tokens,
        glossary = cfg.api_glossary or ""
    }
end
local AI_CARD_CACHE = {}         -- 卡牌级缓存：{ [mod_id] = { [set_key] = { [card_key] = { __teo_shape, __teo_content } } } }
local cache_language
local PENDING_CARD_REQUESTS = {} -- 卡牌级请求跟踪：{ [mod_id.set_key.card_key] = true }
local LAST_HOVERED_TRANSLATION_TARGET = nil

local LOC_REFRESH_DELAY = 0.1
local LOC_REFRESH_CONTEXTS = {}
local refresh_remaining
local popup_targets = setmetatable({}, { __mode = 'k' })
TEO_suspend_ai_resolve = TEO_suspend_ai_resolve or false
local REFRESHING_HOVERED_POPUP = false

local function get_ai_card_id(mod_id, set_key, card_key)
    if not mod_id or not set_key or not card_key then return nil end
    return table.concat({TEO_get_cur_language() or 'zh_CN', mod_id, set_key, card_key}, '.')
end

-- 嵌套的 info_queue 和主牌共用 full_UI_table。弱键不延长弹窗的生命周期。
function TEO_track_ai_popup(ui, mod_id, set_key, card_key, blind_args)
    local id = get_ai_card_id(mod_id, set_key, card_key)
    if type(ui) ~= 'table' or not id then return end
    local targets = popup_targets[ui] or {}
    -- 同步命中缓存时本次 UI 已经用到了新值，无需再重建一次。
    targets[id] = LOC_REFRESH_CONTEXTS[id] or false
    targets.blind = blind_args
    popup_targets[ui] = targets
end

local function TEO_request_localization_refresh(mod_id, set_key, card_key)
    local refresh_id = get_ai_card_id(mod_id, set_key, card_key)
    LOC_REFRESH_CONTEXTS[refresh_id] = {}
    refresh_remaining = refresh_remaining or LOC_REFRESH_DELAY
end

local json = JSON or require("json")

-- 获取 HTTPS 模块
local https = SMODS.https
if not https then
    local status, mod = pcall(require, "SMODS.https")
    if status then
        https = mod
    else
        status, mod = pcall(require, "https")
        if status then https = mod end
    end
end

if not https then
    print("[TEOcean AI] 错误：无法加载 HTTPS 模块，AI 翻译功能不可用！")
end

-- 请求并发控制：免费公共接口在高并发下会直接断开连接，这里统一排队限流
local AI_MAX_CONCURRENT = 3
local AI_STALL_SECONDS = 180
local AI_INFLIGHT = 0
local AI_SLOTS = {}
local AI_TASK_QUEUE = {}
local AI_PUMPING = false

local ai_pump_queue

local AI_MAX_ATTEMPTS = 2
local AI_COMPLETED = 0
local AI_FAILED = 0
local AI_CARD_DONE = 0

local function ai_should_retry(code)
    local numeric = tonumber(code)
    if not numeric or numeric == 0 then
        return true
    end
    return numeric == 408 or numeric == 429 or numeric >= 500
end

local function card_request_active(language)
    return TEO.config.enable_ai_translation and language == (TEO_get_cur_language() or 'zh_CN')
end

local function release_slot(slot)
    if not AI_SLOTS[slot] then return false end
    AI_SLOTS[slot] = nil
    AI_INFLIGHT = AI_INFLIGHT - 1
    return true
end

local function fail_task(task, reason)
    AI_FAILED = AI_FAILED + 1
    print('[TEOcean AI] 请求未完成:', tostring(reason))
    if task.on_failure then pcall(task.on_failure, reason) end
end

local function ai_release_stalled_slots()
    local now = os.time()
    local expired = {}
    for slot, task in pairs(AI_SLOTS) do
        if now - slot.started >= AI_STALL_SECONDS then
            release_slot(slot)
            expired[#expired + 1] = task
        end
    end
    for _, task in ipairs(expired) do fail_task(task, 'timeout') end
    ai_pump_queue()
end

ai_pump_queue = function()
    if AI_PUMPING then return end
    AI_PUMPING = true

    while AI_INFLIGHT < AI_MAX_CONCURRENT and #AI_TASK_QUEUE > 0 do
        local task = table.remove(AI_TASK_QUEUE, 1)
        if task.language and not card_request_active(task.language) then
            pcall(task.on_failure, 'cancelled')
            goto next_task
        end
        local slot = { started = os.time() }
        AI_INFLIGHT = AI_INFLIGHT + 1
        AI_SLOTS[slot] = task

        local started, start_err = pcall(https.asyncRequest, task.url, task.options,
            function(code, body, resp_headers)
                -- 超时后迟到或重复的回调不能再次归还槽位、覆盖新请求的结果。
                if not release_slot(slot) then return end

                if ai_should_retry(code) and (task.attempts or 1) < AI_MAX_ATTEMPTS then
                    task.attempts = (task.attempts or 1) + 1
                    AI_TASK_QUEUE[#AI_TASK_QUEUE + 1] = task
                    if TEO_dbg_print then
                        TEO_dbg_print('[TEOcean AI] 请求失败，重新排队重试:', tostring(code),
                            tostring(task.attempts) .. '/' .. tostring(AI_MAX_ATTEMPTS))
                    end
                    ai_pump_queue()
                    return
                end

                local ok, cb_err = pcall(task.callback, code, body, resp_headers)
                if not ok then
                    fail_task(task, cb_err)
                elseif tonumber(code) == 200 then
                    AI_COMPLETED = AI_COMPLETED + 1
                else
                    AI_FAILED = AI_FAILED + 1
                end
                ai_pump_queue()
            end)

        if not started and release_slot(slot) then
            fail_task(task, start_err)
        end
        ::next_task::
    end

    AI_PUMPING = false
end

local function ai_enqueue_request(url, options, callback, on_failure, priority, language)
    local task = {
        url = url,
        options = options,
        callback = callback,
        on_failure = on_failure,
        language = language,
        priority = priority or 0
    }
    local insert_at = #AI_TASK_QUEUE + 1
    for i = #AI_TASK_QUEUE, 1, -1 do
        if (AI_TASK_QUEUE[i].priority or 0) <= task.priority then break end
        insert_at = i
    end
    table.insert(AI_TASK_QUEUE, insert_at, task)
    ai_pump_queue()
end

-- 攒批：hover 连续扫卡时，把窗口内扫过的卡合并成一次请求
local AI_BATCH_WINDOW = 2.0
local AI_BATCH_PROBE = 0.35
local AI_BATCH_MAX_CARDS = 12
local AI_BATCH_PENDING = {}
local batch_age, batch_quiet = 0, 0
local ai_batch_flush
local ai_send_single

local function ai_batch_add(item)
    if item.preserve_structure or not item.content then
        local ok, err = pcall(ai_send_single, item)
        if not ok then
            PENDING_CARD_REQUESTS[item.card_id] = nil
            print('[TEOcean AI] 构建请求异常:', item.card_id, tostring(err))
        end
        return
    end

    AI_BATCH_PENDING[#AI_BATCH_PENDING + 1] = item
    batch_quiet = 0
    if #AI_BATCH_PENDING >= AI_BATCH_MAX_CARDS or not (Game and Game.update) then
        ai_batch_flush()
    end
end

-- 每一行都可能被模组单独放进一个 UI 区域。
local sys_prompt = [[对**接下来我给你的文本内容**进行翻译成中文，要求如下：
### 输出格式 (必须)
你必须仅返回一个合法的 JSON 对象，不要包含任何额外的 Markdown 代码块标签、前序或后续说明。输入含 cards 时只按下方批量模式输出。单张牌的输出示例：
{
  "name": "翻译后的卡牌名称",
  "text": ["<|TEO1|> 描述行1", "<|TEO2|> 描述行2"]
}
以下是严格遵循的要求：
1. 可以在行内调整中文语序。严格保持每行的位置和含义，不要增删、合并、拆分或交换行
2. 翻译中的游戏术语尽量还原
3. 遇到数字时，统一用阿拉伯数字
4. 保持原有层级、字段数量不变
5. 只翻译字符串值；数字、布尔值、空表、控制标签和键名都不要改
6. 遇到“倍乘”“倍增”时，不需要翻译出来，只需要写数字表示（例如X3、+10)
8. 原文有 TEO 行号时逐个原样保留，例如 <|TEO1|>。没有行号时不要添加。占位符必须留在原行，空行也要保留
10. 如果输入里存在 name/text 结构，保持它；如果存在更深层嵌套，也必须原样保留
11. 不要把多层表拍平，不要合并不同 box
12. 保留 {C:...}、#1#、^^ 等占位符
13. 有 #1#/#2# 几率 的字样时，翻译为“有 #1#/#2# 几率”，不要翻译为“有 #1#/#2# 概率”，并且统一用 / 符号分割分子和分母，分母和分子之间不允许有中文
14. 以下是游戏固定术语表。原文出现对应词汇时必须优先使用指定译名，不要自行换成同义词；每个词汇以|或换行分隔：
Arcana -> 秘术 | Minor Arcana Packs -> 秘术包 | Jumbo Arcana Pack -> 巨型秘术包 | Mega Arcana Pack -> 超级秘术包 | Arcana Pack -> 秘术包
held in hand -> 留在手牌中 | Joker -> 小丑 | give -> 给予 | chance -> 几率 | has a {C:green}#1# in #2# chance -> 有{C:green}#1#/#2#{}几率
first hand -> 第一次出牌 | first played card -> 第一张计分牌 | self destructs -> 自毁 | if -> 如果 | sell -> 售出 | add -> 添加
E.G.O. Gift -> E.G.O. 饰品 | consumable slot -> 消耗牌槽位 | eat -> 吃完了 | Booster Pack -> 补充包 | card back -> 牌套
Ascension power -> 晋升强度 | Ascended hands -> 已晋升牌型 | Mythos Pack -> 神话包 | Mythos -> 神话
loteria_pack -> 乐透包 | zodiac -> 星座 | unique hand -> 不重复的牌型 | final hand of round -> 最后一次出牌 | silly -> 滑稽
Deck -> 牌组 | Blind -> 盲注 | Joker -> 小丑牌 | Ante -> 底注 | Chips -> 筹码 | Mult -> 倍率 | Face Cards -> 人头牌 | Playing Cards -> 游戏牌
Consumable -> 消耗牌 | Spectral -> 幻灵 | Tarot -> 塔罗牌 | Planet -> 星球牌 | Voucher -> 优惠券 | Booster Pack -> 补充包
Edition -> 版本 | Foil -> 闪箔 | Holographic -> 镭射 | Polychrome -> 多彩 | Negative -> 负片 | Eternal -> 永恒卡 | Perishable -> 易腐
Rental -> 租用 | Seal -> 蜡封 | seal -> 蜡封 | Sticker -> 标贴 | Boss Blind -> Boss盲注 | Small Blind -> 小盲注 | Big Blind -> 大盲注
Hand -> 出牌 | Discard -> 弃牌 | Hand Size -> 手牌上限 | Poker Hand -> 牌型 | Flush -> 同花 | Straight -> 顺子
Full House -> 葫芦 | Royal Flush -> 皇家同花顺 | Five of a Kind -> 五条 | Flush Five -> 同花五条 | Flush House -> 同花葫芦
Four of a Kind -> 四条 | Three of a Kind -> 三条 | Two Pair -> 两对 | Pair -> 对子 | High Card -> 高牌
Straight Flush -> 同花顺 | interest -> 利息 | reroll -> 重掷 | shop -> 商店 | round -> 回合 | run -> 赛局/局
debuffed -> 被削弱 | destroy -> 摧毁 | create -> 生成 | copy -> 复制 | random -> 随机 | selected -> 选定
upgrade -> 升级 | level -> 等级 | score -> 计分/得分 | trigger -> 触发 | retrigger -> 重新触发 | ability -> 能力
enhance -> 增强 | enhancement -> 增强效果 | suit -> 花色 | rank -> 点数 | common -> 普通 | uncommon -> 罕见
rare -> 稀有 | legendary -> 传奇 | tag -> 标签 | stake -> 赌注 | challenge -> 挑战 | collection -> 收藏
profile -> 配置 | seed -> 种子 | victory -> 胜利 | defeat -> 失败 | skip -> 跳过 | cash -> 资金/现金
reward -> 奖励 | voucher -> 优惠券 | celestial pack -> 天体包 | standard pack -> 标准包 | spectral pack -> 幻灵包
buffoon pack -> 小丑包 | playing card -> 游戏牌 | stone card -> 石头牌 | glass card -> 玻璃牌 | gold card -> 黄金牌
steel card -> 钢铁牌 | lucky card -> 幸运牌 | wild card -> 万能牌 | bonus card -> 奖励牌 | mult card -> 倍率牌
enhanced card -> 增强卡牌 | debuffed card -> 被削弱的牌 | face down -> 背面朝上 | face up -> 正面朝上
select -> 选择 | choose -> 选择 | use -> 使用 | play -> 打出/出牌 | discard -> 弃掉 | hold -> 持有/留在
gain -> 获得 | lose -> 失去 | earn -> 赚取 | permanent -> 永久 | consecutive -> 连续 | remaining -> 剩余
total -> 总计 | per -> 每 | each -> 每个 | every -> 每一 | when -> 当...时 | if -> 如果 | at end of -> 在...结束时
at start of -> 在...开始时 | in shop -> 在商店中 | in hand -> 在手牌中 | in deck -> 在牌组中 | in run -> 在本赛局中
most played -> 最常用的 | final -> 最后的 | additional -> 额外的 | base -> 基础 | extra -> 额外 | free -> 免费
cost -> 花费 | price -> 价格 | sell value -> 售价 | money -> 资金 | dollar -> 美元 | cash -> 现金
chips -> 筹码 | mult -> 倍率 | X mult -> X倍率 | plus -> 加 | minus -> 减 | times -> 乘以 | chance -> 几率
probability -> 概率 | luck -> 幸运 | hex -> 妖法 | soul -> 灵魂 | aura -> 光环 | ankh -> 生命十字章
cryptid -> 神秘生物 | deja vu -> 既视感 | ectoplasm -> 灵质 | familiar -> 使魔 | grim -> 严峻 | immolate -> 火祭
incantation -> 咒语 | medium -> 灵媒 | ouija -> 占卜 | sigil -> 符印 | talisman -> 护身符 | trance -> 入迷
wraith -> 幽灵 | black hole -> 黑洞 | ceres -> 谷神星 | earth -> 地球 | eris -> 阋神星 | jupiter -> 木星
mars -> 火星 | mercury -> 水星 | neptune -> 海王星 | planet x -> X行星 | pluto -> 冥王星 | saturn -> 土星
uranus -> 天王星 | venus -> 金星 | dwarf planet -> 矮行星 | the chariot -> 战车 | death -> 死神 | the devil -> 恶魔
the emperor -> 皇帝 | the empress -> 皇后 | the fool -> 愚者 | the hanged man -> 倒吊人 | the hierophant -> 教皇
the hermit -> 隐者 | the high priestess -> 女祭司 | judgement -> 审判 | justice -> 正义 | the lovers -> 恋人
the magician -> 魔术师 | the moon -> 月亮 | the star -> 星星 | strength -> 力量 | the sun -> 太阳 | temperance -> 节制
the tower -> 塔 | the wheel of fortune -> 命运之轮 | the world -> 世界
特殊规则：
Sticker -> 标贴（仅在key包含stack关键字时应用此规则）否则统一应用：Sticker -> 贴纸
当且仅当"有 1/2 几率" "have #1#/#2# chance" 意思相近的字样出现时译作'几率'否则一律翻译为概率
如果是某种卡牌名称叫法，应该直接称呼为 XX牌 而不是 XX卡牌
卡牌 -> 牌：译文里不要出现"卡牌"二字，一律写成"牌"（例如"所有卡牌"->"所有牌"，"这张卡牌"->"这张牌"）
]]
TEO_ai_sys_prompt = sys_prompt

local tree_sys_prompt = sys_prompt

-- 统一处理接口结果与历史缓存，只接受字符串行或 SMODS 的二维描述框。
local function normalize_lines(value, expected)
    if type(value) == 'string' then value = {value} end
    if not TEO_is_sequence_table(value) then return nil end
    local boxes = type(value[1]) == 'table'
    if expected ~= nil and boxes ~= TEO_table_has_nested_table(expected) then return nil end
    if boxes and expected and #expected ~= #value then return nil end
    local lines = {}
    for i, line in ipairs(value) do
        if not boxes and type(line) == 'string' then
            lines[i] = line
        elseif boxes and type(line) == 'table' and not TEO_table_has_nested_table(line) then
            lines[i] = normalize_lines(line, expected and expected[i])
            if not lines[i] then return nil end
        else
            return nil
        end
    end
    return lines
end

local function needs_row_ids(text)
    return type(text) == 'table' and (#text > 1 or type(text[1]) == 'table')
end

-- 原文决定每行的目标位置。行号只用于传输，不写入游戏本地化或缓存。
local function map_description_rows(text, transform)
    local result, index = {}, 0
    local function row(line)
        index = index + 1
        return transform(line, index)
    end
    for i, box in ipairs(text) do
        if type(box) == 'table' then
            result[i] = {}
            for j, line in ipairs(box) do result[i][j] = row(line) end
        else
            result[i] = row(box)
        end
    end
    return result
end

local function numbered_payload(source)
    if type(source) ~= 'table' or not needs_row_ids(source.text) then return source end
    if not normalize_lines(source.text) then return nil end
    local text = map_description_rows(source.text, function(line, i)
        return '<|TEO' .. i .. '|> ' .. line
    end)
    local payload = TEO_deep_copy(source)
    payload.text = text
    return payload
end

local function row_variables(line)
    local vars = {}
    for variable in line:gmatch('#%d+#') do vars[#vars + 1] = variable end
    for element in line:gmatch('element:%d+') do vars[#vars + 1] = element end
    for element in line:gmatch('#[^#\r\n]+#') do vars[#vars + 1] = element end
    table.sort(vars)
    return table.concat(vars)
end

-- 有些模组直接按 text_parsed 的下标分区。即使译文被压成一维、调序或拼到
-- 同一字符串中，也可按行号复位。旧版无行号时要求行数和每行的变量都吻合。
local function restore_description_rows(value, expected)
    local text = normalize_lines(value)
    if not text then return nil, '描述结构无效' end
    local original = TEO_collect_text_parts(expected)
    local flat = table.concat(TEO_collect_text_parts(text), '\n'):gsub('\r\n?', '\n')
    local rows = {}
    if flat:find('<|TEO', 1, true) then
        flat = flat:gsub('(<|TEO%d+|>)', '\n%1')
        for part in flat:gmatch('[^\n]+') do
            if part:find('%S') then
                local id, line = part:match('^%s*<|TEO(%d+)|>%s*(.-)%s*$')
                local i = tonumber(id)
                if not i or i < 1 or i > #original or line:find('<|TEO', 1, true) then return nil, '行号无效' end
                if rows[i] then return nil, '行号重复 ' .. i end
                rows[i] = line
            end
        end
    else
        for line in (flat .. '\n'):gmatch('([^\n]*)\n') do rows[#rows + 1] = line end
        if #rows < #original then
            -- 旧缓存和 #DESC# 响应有时会省略用于排版的空行。
            for i, line in ipairs(original) do
                if not line:find('%S') and i <= #rows + 1 then table.insert(rows, i, line) end
            end
        end
        if #rows ~= #original then return nil, ('行数不符 %d/%d'):format(#rows, #original) end
    end
    for i, line in ipairs(original) do
        if not line:find('%S') then
            rows[i] = line
        elseif not rows[i] or not rows[i]:find('%S') then
            return nil, '缺少描述行 ' .. i
        elseif row_variables(line) ~= row_variables(rows[i]) then
            return nil, '变量不符，行号 ' .. i
        end
    end
    return map_description_rows(expected, function(_, i) return rows[i] end)
end

local function normalize_card_translation(data, expected, manual)
    expected = type(expected) == 'table' and expected or {}
    if type(data) == 'string' then data = {data} end
    if type(data) ~= 'table' then return nil end
    if TEO_is_sequence_table(data) then
        -- 旧版纯文本数组只有在原文有名称时才拆出首行。
        local count = #TEO_collect_text_parts(expected.text)
        local text_only = needs_row_ids(expected.text) and (#data == count or type(data[1]) == 'table')
        if not text_only and ((expected.name and count == 0) or (#data > 1 and (expected.name or not expected.text))) then
            local text = {}
            for i = 2, #data do text[#text + 1] = data[i] end
            data = {name = data[1], text = text}
        else
            data = {text = data}
        end
    end

    local result = {}
    if data.name and data.name ~= '' then
        local name = normalize_lines(data.name)
        if not name or TEO_table_has_nested_table(name) then return nil end
        for _, line in ipairs(name) do
            if line:find('<|TEO', 1, true) then return nil, 'layout', '名称中含行号' end
        end
        local multiline = type(expected.name) == 'table' or (not expected.name and #name > 1)
        result.name = multiline and name or table.concat(name, ' ')
    end
    for _, field in ipairs({'text', 'unlock'}) do
        local value = data[field]
        if value and value ~= '' and not (type(value) == 'table' and not next(value)) then
            if field == 'text' and not manual and needs_row_ids(expected.text) then
                local detail
                result.text, detail = restore_description_rows(value, expected.text)
                if not result.text then return nil, 'layout', detail end
            else
                result[field] = normalize_lines(value, expected[field])
            end
            if not result[field] then return nil end
        end
    end
    if not TEO_loc_has_content(result) then return nil, nil, '没有可用译文' end
    -- 只有名称的残缺结果不能挡住整段描述的后续重试。
    if TEO_loc_has_content({text = expected.text}) then
        if not TEO_loc_has_content({text = result.text}) then
            return nil, needs_row_ids(expected.text) and 'layout' or nil, '缺少描述'
        end
    elseif TEO_loc_has_content({unlock = expected.unlock}) and not result.unlock then
        return nil
    end
    return result
end

local strip_runtime_loc_metadata = TEO_strip_runtime_loc_metadata

local TERM_MEMORY = {}
local TERM_INDEX = {}
local TERM_LIMIT = 60
local TERM_PROMPT_LIMIT = 20
local TERM_SAVE_INTERVAL = 5
local terms_language
local TERMS_DIRTY = false
local TERMS_LAST_SAVE = 0

local function terms_file()
    if not TEO or not TEO.path then return nil end
    local lang = TEO_get_cur_language and TEO_get_cur_language() or 'zh_CN'
    return TEO.path .. 'impl/ai/terms_' .. lang .. '.lua'
end

local function normalize_term(text)
    if type(text) ~= 'string' then return nil end
    local trimmed = text:match('^%s*(.-)%s*$') or text
    if trimmed == '' or #trimmed > 48 then return nil end
    if trimmed:find('[\r\n]') then return nil end
    return trimmed
end

local function term_has_cjk(text)
    for i = 1, #text do
        local b = text:byte(i)
        if b >= 0xE4 and b <= 0xE9 then return true end
    end
    return false
end

local function load_terms()
    local language = TEO_get_cur_language() or 'zh_CN'
    if terms_language == language then return end
    terms_language = language
    TERM_MEMORY, TERM_INDEX = {}, {}
    TERMS_DIRTY, TERMS_LAST_SAVE = false, 0

    local path = terms_file()
    if not path or not NFS.getInfo(path) or not TEO_read_loc_file then return end

    local ok, data = pcall(TEO_read_loc_file, path)
    if not ok or type(data) ~= 'table' then return end

    for _, item in ipairs(data) do
        if type(item) == 'table' then
            local src = normalize_term(item.src)
            local dst = normalize_term(item.dst)
            if src and dst and src ~= dst and not TERM_INDEX[src] then
                TERM_INDEX[src] = dst
                TERM_MEMORY[#TERM_MEMORY + 1] = { src = src, dst = dst }
            end
        end
    end
end

local function save_terms(force)
    if not TERMS_DIRTY or not TEO or not TEO.path then return end
    if terms_language ~= (TEO_get_cur_language() or 'zh_CN') then return end

    local t = os.time()
    if not force and (t - TERMS_LAST_SAVE) < TERM_SAVE_INTERVAL then return end

    local root = TEO.path .. 'impl/ai/'
    if not NFS.getInfo(root) then
        TEO_fs_call(NFS.createDirectory, root)
    end

    local path = terms_file()
    if not path then return end

    local body = TEO_table_to_lua and TEO_table_to_lua(TERM_MEMORY, '') or '{}'
    local ok = TEO_fs_call(NFS.write, path, 'return ' .. body .. '\n')
    if ok then
        TERMS_DIRTY = false
        TERMS_LAST_SAVE = t
    end
end

function TEO_remember_term(src, dst)
    load_terms()

    local s = normalize_term(src)
    local d = normalize_term(dst)
    if not s or not d or s == d then return false end
    if term_has_cjk(s) then return false end
    if TERM_INDEX[s] then return false end

    TERM_INDEX[s] = d
    TERM_MEMORY[#TERM_MEMORY + 1] = { src = s, dst = d }

    if #TERM_MEMORY > TERM_LIMIT then
        local removed = table.remove(TERM_MEMORY, 1)
        if removed then TERM_INDEX[removed.src] = nil end
    end

    TERMS_DIRTY = true
    save_terms(false)
    return true
end

function TEO_save_terms()
    save_terms(true)
end

function TEO_get_term_count()
    load_terms()
    return #TERM_MEMORY
end

local function build_term_block(payload_text)
    load_terms()
    if #TERM_MEMORY == 0 then return '' end

    local lower = type(payload_text) == 'string' and payload_text:lower() or ''
    local picked = {}

    for i = #TERM_MEMORY, 1, -1 do
        local term = TERM_MEMORY[i]
        if lower == '' or lower:find(term.src:lower(), 1, true) then
            picked[#picked + 1] = term
            if #picked >= TERM_PROMPT_LIMIT then break end
        end
    end

    if #picked == 0 then return '' end

    local lines = { '', '### 已确定的译名（必须沿用，不要另译）' }
    for i = #picked, 1, -1 do
        lines[#lines + 1] = picked[i].src .. ' -> ' .. picked[i].dst
    end
    return table.concat(lines, '\n')
end

local function build_ai_system_prompt(preserve_structure, payload_text)
    local base = preserve_structure and tree_sys_prompt or sys_prompt
    return "You are a professional game localization expert. " .. base .. build_term_block(payload_text)
end

local function format_ai_debug_value(value)
    local text
    if type(value) == 'string' then
        text = value
    elseif type(value) == 'table' then
        local ok, encoded = pcall(json.encode, value)
        text = ok and encoded or tostring(value)
    else
        text = tostring(value)
    end

    local max_len = 20000
    if #text > max_len then
        return text:sub(1, max_len) .. "\n...[truncated " .. tostring(#text - max_len) .. " chars]"
    end
    return text
end

local function debug_ai_api_success(card_id, provider, code, body, parsed_data, content, parsed_content, preserve_structure)
    if not TEO_dbg_print then return end

    -- TEO_dbg_print("[TEOcean AI Debug] API success:", card_id, provider, "code=", tostring(code),
    --     "shape=", preserve_structure and "tree" or "flat")
    -- TEO_dbg_print("[TEOcean AI Debug] Raw API body:", format_ai_debug_value(body))
    -- TEO_dbg_print("[TEOcean AI Debug] Provider parsed data:", format_ai_debug_value(parsed_data))
    -- TEO_dbg_print("[TEOcean AI Debug] Extracted content:", format_ai_debug_value(content))
    -- TEO_dbg_print("[TEOcean AI Debug] Parsed translation:",
    --     format_ai_debug_value(strip_runtime_loc_metadata(parsed_content)))
end

local function build_batch_card_text(source_payload)
    local name_parts, text_parts = {}, {}

    if type(source_payload) == 'string' then
        text_parts[1] = source_payload
    elseif type(source_payload) == 'table' then
        if source_payload.name ~= nil then
            TEO_collect_text_parts(source_payload.name, name_parts)
        end
        if source_payload.text ~= nil then
            TEO_collect_text_parts(source_payload.text, text_parts)
        end
    end

    local parts = {}
    if #name_parts > 0 then
        parts[#parts + 1] = '#NAME#'
        parts[#parts + 1] = table.concat(name_parts, " ")
    end
    if #text_parts > 0 then
        parts[#parts + 1] = '#DESC#'
        for i = 1, #text_parts do
            parts[#parts + 1] = text_parts[i]
        end
    end

    if #parts == 0 then return nil end
    return table.concat(parts, "\n"), #name_parts > 0, #text_parts > 0
end

local function parse_marked_translation(text, has_name, has_text)
    if type(text) ~= 'string' or text == "" then return nil end

    -- 接口偶尔把两个分段标记和正文合并到同一行。
    text = text:gsub('#DESC#', '\n#DESC#')
    local name, lines = nil, {}
    local section = nil
    for line in text:gmatch('[^\r\n]+') do
        local trimmed = line:match('^%s*(.-)%s*$') or line
        local rest
        local name_pos = trimmed:find('#NAME#', 1, true)
        local desc_pos = trimmed:find('#DESC#', 1, true)
        if name_pos then
            section = 'name'
            rest = trimmed:sub(name_pos + 6)
        elseif desc_pos then
            section = 'desc'
            rest = trimmed:sub(desc_pos + 6)
        else
            rest = trimmed
        end
        rest = rest:match('^%s*(.-)%s*$') or rest

        if rest ~= "" then
            if section == 'name' then
                name = name and (name .. " " .. rest) or rest
            else
                lines[#lines + 1] = rest
            end
        end
    end

    if has_name and (name == nil or name == "") then return nil end
    if #lines == 0 and (has_text or not name) then return nil end

    if name and name ~= "" then
        return { name = name, text = lines }
    end
    return { text = lines }
end

local function encode_ai_source_payload(source_payload)
    if type(source_payload) == 'string' then
        return source_payload
    end
    if not TEO_loc_has_content(source_payload) then return nil, 'empty payload' end
    local ok, encoded = pcall(json.encode, strip_runtime_loc_metadata(source_payload))
    if not ok then return nil, encoded end
    return encoded
end

local function pack_ai_cache_entry(content, preserve_structure)
    if type(content) == 'table' then
        content = strip_runtime_loc_metadata(content)
    end
    return {
        __teo_shape = preserve_structure and 'tree' or 'flat',
        __teo_content = content
    }
end

local function normalize_ai_cache_entry(card_data)
    if type(card_data) == 'table' and card_data.__teo_content ~= nil then
        local preserve_structure = card_data.__teo_shape == 'tree'
        return {
            __teo_shape = preserve_structure and 'tree' or 'flat',
            __teo_content = type(card_data.__teo_content) == 'table'
                and strip_runtime_loc_metadata(card_data.__teo_content)
                or card_data.__teo_content
        }
    end

    local preserve_structure = type(card_data) == 'table' and TEO_loc_translation_uses_tree and
        TEO_loc_translation_uses_tree(card_data) or false
    return pack_ai_cache_entry(card_data, preserve_structure)
end

local function resolve_actual_set_key(set_key)
    if TEO_resolve_actual_loc_set_key then
        return TEO_resolve_actual_loc_set_key(set_key)
    end
    local localization_set_map = {
        ['Booster'] = 'Other',
    }
    return localization_set_map[set_key] or set_key
end

-- 按条目跟踪，而非永久标记 mod/set/key。重载语言包后同一个 key 可能已是人工译文。
local runtime_ai_entries = setmetatable({}, { __mode = 'k' })

local function mark_runtime_override_source(entry, source)
    if source == 'ai' or source == 'cache' then
        runtime_ai_entries[entry] = TEO_deep_copy({name = entry.name, text = entry.text, unlock = entry.unlock})
    end
end

function TEO_is_runtime_ai_entry(entry)
    local snapshot = runtime_ai_entries[entry]
    return snapshot and TEO_loc_equals(entry, snapshot)
end

--- 计算简单哈希
local function get_text_hash(text)
    if not text then return "nil" end
    local hash = 5381
    local len = string.len(text)
    for i = 1, len do
        hash = math.fmod(((hash * 33) + string.byte(text, i)), 4294967296)
    end
    return string.format("%08x", hash)
end

--- 持久化缓存管理（卡牌级别）
--- 结构: impl/ai/<mod_id>/<lang>.lua
--- 文件格式: return { descriptions = { [set_key] = { [card_key] = { __teo_shape = 'tree'|'flat', __teo_content = ... } } } }
local function load_ai_card_cache(mod_id)
    if not TEO or not TEO.path or not mod_id then return end
    local lang = TEO_get_cur_language() or 'zh_CN'
    if cache_language ~= lang then
        AI_CARD_CACHE, cache_language = {}, lang
    end
    if AI_CARD_CACHE[mod_id] then return end -- 已加载

    AI_CARD_CACHE[mod_id] = {}
    local cache_file = TEO.path .. 'impl/ai/' .. mod_id .. '/' .. lang .. '.lua'

    -- 如果新格式文件不存在，尝试从旧格式迁移
    if not NFS.getInfo(cache_file) then
        local old_cache_base = TEO.path .. 'impl/ai/' .. mod_id .. '/'
        if NFS.getInfo(old_cache_base) then
            -- 尝试迁移旧的JSON格式
            local migrated_data = { descriptions = {} }
            local sets = NFS.getDirectoryItems(old_cache_base) or {}

            for _, set_name in ipairs(sets) do
                local set_dir = old_cache_base .. set_name .. '/'
                if NFS.getInfo(set_dir) and NFS.getInfo(set_dir).type == 'directory' then
                    migrated_data.descriptions[set_name] = {}
                    local cards = NFS.getDirectoryItems(set_dir) or {}

                    for _, file_name in ipairs(cards) do
                        if file_name:match('%.json$') then
                            local card_key = file_name:gsub('%.json$', '')
                            local file_path = set_dir .. file_name
                            local content = NFS.read(file_path)
                            if content then
                                local success, data = pcall(json.decode, content)
                                if success and data then
                                    migrated_data.descriptions[set_name][card_key] = normalize_ai_cache_entry(data)
                                end
                            end
                        end
                    end
                end
            end

            -- 如果成功迁移了数据，保存为新格式
            if next(migrated_data.descriptions) then
                -- 创建目录
                local cache_dir = TEO.path .. 'impl/ai/' .. mod_id .. '/'
                if not NFS.getInfo(cache_dir) then
                    TEO_fs_call(NFS.createDirectory, cache_dir)
                end

                -- 保存为lua格式
                local lua_content = 'return ' ..
                    (TEO_table_to_lua and TEO_table_to_lua(migrated_data, '') or json.encode(migrated_data)) .. '\n'
                local ok = TEO_fs_call(NFS.write, cache_file, lua_content)

                if ok and TEO_dbg_print then
                    TEO_dbg_print("[TEO AI Cache] 已迁移旧缓存:", mod_id, "to", cache_file)
                end
            end
        end

        -- 重新检查文件是否存在
        if not NFS.getInfo(cache_file) then return end
    end

    -- 读取lua格式的缓存文件
    local data = TEO_read_loc_file and TEO_read_loc_file(cache_file)
    if data and type(data) == 'table' and data.descriptions then
        for set_key, set_data in pairs(data.descriptions) do
            if type(set_data) == 'table' then
                AI_CARD_CACHE[mod_id][set_key] = AI_CARD_CACHE[mod_id][set_key] or {}
                for card_key, card_data in pairs(set_data) do
                    AI_CARD_CACHE[mod_id][set_key][card_key] = normalize_ai_cache_entry(card_data)
                end
            end
        end
    end

    if TEO_dbg_print then TEO_dbg_print("[TEO AI Cache] 已加载缓存，modid=" .. mod_id .. " from " .. cache_file) end
end

local function persist_ai_card_cache(mod_id, log_set_key, log_card_key)
    if not TEO or not TEO.path or not mod_id then return false end
    local lang = TEO_get_cur_language and TEO_get_cur_language() or 'zh_CN'
    local cache_dir = TEO.path .. 'impl/ai/' .. mod_id .. '/'
    local cache_file = cache_dir .. lang .. '.lua'

    -- 创建目录结构
    if not NFS.getInfo(TEO.path .. 'impl/ai/') then
        local ok, err = TEO_fs_call(NFS.createDirectory, TEO.path .. 'impl/ai/')
        if not ok then
            print('[TEOcean AI Cache] 创建缓存目录失败:', err)
            return false
        end
    end
    if not NFS.getInfo(cache_dir) then
        local ok, err = TEO_fs_call(NFS.createDirectory, cache_dir)
        if not ok then
            print('[TEOcean AI Cache] 创建缓存目录失败:', err)
            return false
        end
    end

    -- 构建完整的缓存数据结构
    local cache_data = { descriptions = {} }
    for s_key, s_data in pairs(AI_CARD_CACHE[mod_id] or {}) do
        if type(s_data) == 'table' and next(s_data) then
            cache_data.descriptions[s_key] = cache_data.descriptions[s_key] or {}
            for c_key, c_data in pairs(s_data) do
                if type(c_data) == 'table' and c_data.__teo_content ~= nil then
                    cache_data.descriptions[s_key][c_key] =
                        pack_ai_cache_entry(c_data.__teo_content, c_data.__teo_shape == 'tree')
                end
            end
        end
    end

    -- 序列化并保存为lua格式
    local lua_content = 'return ' ..
        (TEO_table_to_lua and TEO_table_to_lua(cache_data, '') or json.encode(cache_data)) .. '\n'
    local ok, err = TEO_fs_call(NFS.write, cache_file, lua_content)

    if ok then
        if TEO_dbg_print then
            TEO_dbg_print("[TEOcean AI Cache] 已保存缓存:", mod_id, log_set_key or "", log_card_key or "", "to", cache_file)
        end
        return true
    else
        print("[TEOcean AI Cache] 保存缓存失败:", err)
        return false
    end
end

local function save_ai_card_cache(mod_id, set_key, card_key, content, preserve_structure, dirty_mods)
    if not TEO or not TEO.path or not mod_id or not set_key or not card_key then return end

    -- 更新内存缓存
    load_ai_card_cache(mod_id)
    AI_CARD_CACHE[mod_id][set_key] = AI_CARD_CACHE[mod_id][set_key] or {}
    AI_CARD_CACHE[mod_id][set_key][card_key] = pack_ai_cache_entry(content, preserve_structure == true)

    if dirty_mods then
        dirty_mods[mod_id] = true
    else
        persist_ai_card_cache(mod_id, set_key, card_key)
    end
end

-- 获取卡片的AI翻译缓存
function TEO_get_ai_card_translation(mod_id, set_key, card_key, expected)
    if not mod_id or not set_key or not card_key then return nil end

    -- 确保缓存已加载
    load_ai_card_cache(mod_id)

    if AI_CARD_CACHE[mod_id] and
        AI_CARD_CACHE[mod_id][set_key] and
        AI_CARD_CACHE[mod_id][set_key][card_key] then
        local entry = AI_CARD_CACHE[mod_id][set_key][card_key]
        if type(entry) == 'table' and entry.__teo_content ~= nil then
            -- 旧缓存可能因 *_parsed 被误标为 tree，按实际内容验证，不丢弃可用的译文。
            local content = normalize_card_translation(entry.__teo_content, expected)
            if content then return content, TEO_loc_translation_uses_tree(content) end
        end
    end

    return nil
end

function TEO_set_last_hovered_translation_target(mod_id, set_key, card_key, display_name)
    if not mod_id or mod_id == 'base' or not set_key or not card_key then return end

    LAST_HOVERED_TRANSLATION_TARGET = {
        mod_id = mod_id,
        set_key = set_key,
        card_key = card_key,
        display_name = display_name or card_key,
        timestamp = G and G.TIMERS and G.TIMERS.REAL or nil
    }
end

function TEO_get_last_hovered_translation_target()
    if not LAST_HOVERED_TRANSLATION_TARGET then return nil end

    return {
        mod_id = LAST_HOVERED_TRANSLATION_TARGET.mod_id,
        set_key = LAST_HOVERED_TRANSLATION_TARGET.set_key,
        card_key = LAST_HOVERED_TRANSLATION_TARGET.card_key,
        display_name = LAST_HOVERED_TRANSLATION_TARGET.display_name,
        timestamp = LAST_HOVERED_TRANSLATION_TARGET.timestamp
    }
end

function TEO_clear_ai_card_translation(mod_id, set_key, card_key)
    if not TEO or not TEO.path or not mod_id or not set_key or not card_key then return false end

    load_ai_card_cache(mod_id)

    if not AI_CARD_CACHE[mod_id] or not AI_CARD_CACHE[mod_id][set_key] or
        AI_CARD_CACHE[mod_id][set_key][card_key] == nil then
        return false
    end

    AI_CARD_CACHE[mod_id][set_key][card_key] = nil
    if not next(AI_CARD_CACHE[mod_id][set_key]) then
        AI_CARD_CACHE[mod_id][set_key] = nil
    end

    persist_ai_card_cache(mod_id, set_key, card_key)
    return true
end

function TEO_retranslate_last_hovered_card()
    local target = TEO_get_last_hovered_translation_target and TEO_get_last_hovered_translation_target() or nil
    if not target then
        print('[TEOcean AI] 没有可重译的悬停卡牌')
        return false
    end

    local TEO_mod = TEO_get_mod and TEO_get_mod() or TEO
    if not (TEO_mod and TEO_mod.config and TEO_mod.config.enable_ai_translation) then
        print('[TEOcean AI] AI 翻译未启用，无法重译')
        return false
    end

    local card_id = get_ai_card_id(target.mod_id, target.set_key, target.card_key)
    if card_id and PENDING_CARD_REQUESTS[card_id] then
        print('[TEOcean AI] 该卡牌已有翻译请求进行中:', card_id)
        return false
    end

    if not TEO_get_original_localization or not TEO_request_ai_translation then
        print('[TEOcean AI] 重译接口未就绪')
        return false
    end

    local original_data = TEO_get_original_localization(target.mod_id, target.set_key, target.card_key, true, "source")
    if not original_data then
        print('[TEOcean AI] 未找到原始本地化，无法重译:', card_id or target.card_key)
        return false
    end

    local preserve_structure = type(original_data) == 'table' and TEO_loc_translation_uses_tree and
        TEO_loc_translation_uses_tree(original_data) or false

    local queued = TEO_request_ai_translation(
        original_data,
        target.mod_id,
        target.set_key,
        target.card_key,
        preserve_structure,
        original_data,
        true
    )

    if queued then
        print('[TEOcean AI] 已重新请求翻译:', card_id or target.card_key)
    end
    return queued == true
end

-- 只解开已知的包装，最多额外解码一次，避免按猜测修补不完整的 JSON。
local function decode_translation_json(content)
    local clean = content:gsub('^%s*```[Jj][Ss][Oo][Nn]', ''):gsub('^%s*```', ''):gsub('```%s*$', '')
    clean = TEO_trim_string(clean)
    local ok, data = pcall(json.decode, clean)
    if ok and type(data) == 'string' and (data:match('^%s*%{%s*"') or data:match('^%s*%[%s*"')) then
        clean = TEO_trim_string(data)
        ok, data = pcall(json.decode, clean)
    end
    return ok, data, clean
end

local function parse_ai_response(content, preserve_structure, expected_shape)
    local layout_failure = needs_row_ids(expected_shape and expected_shape.text) and 'layout' or nil
    if type(content) ~= 'string' then return nil, layout_failure, '响应不是文本' end
    local success, data, clean = decode_translation_json(content)
    if success then
        if type(data) == 'table' and type(data.cards) == 'table' and #data.cards == 1 then
            data = data.cards[1]
        end
        if type(data) == 'string' and data:find('#DESC#', 1, true) then
            data = parse_marked_translation(data)
        end
    elseif clean:match('^%{%s*"') or clean:match('^%[%s*"') then
        return nil, layout_failure, '译文 JSON 损坏'
    elseif clean:find('#NAME#', 1, true) or clean:find('#DESC#', 1, true) then
        data = parse_marked_translation(clean)
    elseif preserve_structure then
        return nil, layout_failure, '缺少结构化译文'
    else
        data = {}
        for line in clean:gmatch('[^\r\n]+') do data[#data + 1] = line end
    end
    local translated, reason, detail = normalize_card_translation(data, expected_shape)
    return translated, reason or (not translated and layout_failure or nil), detail
end

local function rebuild_loc_parsed_lines(lines)
    if type(lines) ~= 'table' then
        return {}
    end

    local parsed = {}
    for i = 1, #lines do
        local line = lines[i]
        if type(line) == 'table' then
            parsed[i] = rebuild_loc_parsed_lines(line)
        else
            parsed[i] = TEO_parse_loc_line(tostring(line or ""))
        end
    end
    return parsed
end

local function rebuild_loc_parsed_field(value)
    if value == nil then
        return nil
    end
    if type(value) == 'table' then
        return rebuild_loc_parsed_lines(value)
    end
    return { TEO_parse_loc_line(tostring(value or "")) }
end

local function sync_runtime_loc_parsed_fields(loc_data)
    if type(loc_data) ~= 'table' then
        return loc_data
    end

    loc_data.name_parsed = rebuild_loc_parsed_field(loc_data.name) or {}
    loc_data.text_parsed = rebuild_loc_parsed_field(loc_data.text) or {}
    if loc_data.unlock ~= nil then
        loc_data.unlock_parsed = rebuild_loc_parsed_field(loc_data.unlock) or {}
    else
        loc_data.unlock_parsed = nil
    end
    return loc_data
end

local function refresh_hovered_card_popup(completed)
    if REFRESHING_HOVERED_POPUP or TEO_suspend_ai_resolve then return end
    local controller = G and G.CONTROLLER
    local target = controller and controller.hovering and controller.hovering.target
    if not target or target.REMOVED or not target.config or not target.children then return end
    local old_popup = target.children.h_popup
    if not old_popup or old_popup.REMOVED then return end

    local config = target.config
    local old_ui, old_def, old_config = target.ability_UIBox_table, config.h_popup, config.h_popup_config
    local targets = popup_targets[old_def] or popup_targets[old_ui]
    if not targets then return end
    local matches = false
    for id, update in pairs(completed) do
        if targets[id] ~= nil and targets[id] ~= update then matches = true; break end
    end
    if not matches then return end

    REFRESHING_HOVERED_POPUP = true
    TEO_suspend_ai_resolve = true
    local ok, err = pcall(function()
        local args = targets.blind
        if args then
            config.h_popup = create_UIBox_blind_popup(args.blind, args.discovered, args.vars)
        else
            target.ability_UIBox_table = target:generate_UIBox_ability_table()
            config.h_popup = G.UIDEF.card_h_popup(target)
            config.h_popup_config = target:align_h_popup()
        end
        -- Node.hover 只在 h_popup 为空时创建。新弹窗建好再移除旧弹窗。
        target.children.h_popup = nil
        Node.hover(target)
        assert(target.children.h_popup, '未生成弹窗')
    end)
    TEO_suspend_ai_resolve = false
    REFRESHING_HOVERED_POPUP = false
    if ok then
        old_popup:remove()
    else
        local partial = target.children.h_popup
        target.ability_UIBox_table, config.h_popup, config.h_popup_config = old_ui, old_def, old_config
        target.children.h_popup = old_popup
        if partial and partial ~= old_popup then pcall(partial.remove, partial) end
        print('[TEOcean AI] 刷新悬停弹窗失败，保留原弹窗:', tostring(err))
    end
end

--- 将翻译结果应用到游戏内存 (Runtime Override)
function TEO_apply_ai_override(mod_id, set_key, card_key, translated_content, preserve_structure, expected_shape, source)
    if not mod_id or not set_key or not card_key or not translated_content then return end
    source = source or 'ai'

    if TEO_dbg_print then
        TEO_dbg_print("[TEOcean AI Check] 尝试应用 Override - Mod:", mod_id, "Set:", set_key, "Key:",
            card_key, "Source:", source)
    end

    if not G or not G.localization or not G.localization.descriptions then return end

    local actual_set_key = resolve_actual_set_key(set_key)

    if source ~= 'manual' and TEO_get_protected_manual_localization then
        local manual_loc, manual_is_tree, manual_source = TEO_get_protected_manual_localization(
            mod_id,
            set_key,
            card_key,
            { source_data = expected_shape }
        )
        if manual_loc then
            if TEO_dbg_print then
                TEO_dbg_print("[TEOcean AI] 检测到人工翻译，跳过 AI Override:", manual_source, mod_id, set_key,
                    card_key)
            end
            return false, 'manual_exists', manual_loc, manual_is_tree
        end
    end

    local descriptions = G.localization.descriptions
    local target_set = descriptions[actual_set_key] or {}
    local current = target_set[card_key]
    local expected = expected_shape or current
    if source == 'manual' then
        -- 人工翻译可自行调整行数及分框。
        expected = translated_content
    elseif type(current) == 'table' and type(expected) == 'table' and needs_row_ids(current.text)
        and needs_row_ids(expected.text) and (TEO_table_has_nested_table(current.text) or TEO_table_has_nested_table(expected.text)) then
        -- 前面已排除人工译文，保留模组实际使用的分区，包括加载后重新分框的情况。
        expected = current
    end
    local translated = normalize_card_translation(translated_content, expected, source == 'manual')
    if not translated then return false, 'invalid' end

    -- 只替换实际翻译过的字段，保留 mod 的扩展数据。这里不能写入
    -- TEO_localization_backup：那是运行时语言包独有的可逆补丁快照。
    local updated = {}
    if type(current) == 'table' then
        for k, v in pairs(current) do updated[k] = v end
    end
    for k, v in pairs(translated) do updated[k] = v end
    sync_runtime_loc_parsed_fields(updated)
    -- 原始字符串相同并不代表游戏读取的 *_parsed 也相同。
    if TEO_deep_equal(current, updated) then
        return false, 'unchanged'
    end
    descriptions[actual_set_key] = target_set
    target_set[card_key] = updated
    mark_runtime_override_source(updated, source)
    TEO_request_localization_refresh(mod_id, set_key, card_key)
    return true
end

local function term_from_value(value)
    if type(value) == 'string' then return value end
    if type(value) == 'table' and TEO_collect_text_parts then
        local parts = {}
        TEO_collect_text_parts(value, parts)
        if #parts > 0 then return table.concat(parts, ' ') end
    end
    return nil
end

local function ai_commit_translation(item, parsed, dirty_mods)
    if item.language ~= (TEO_get_cur_language() or 'zh_CN') or not TEO.config.enable_ai_translation then return end
    -- 回包时再检查一次人工翻译；先更新渲染数据，持久化或术语表失败不应阻止显示。
    local applied, reason, manual, manual_tree = TEO_apply_ai_override(item.mod_id, item.set_key, item.card_key,
        parsed, item.preserve_structure, item.expected_shape, 'ai')
    if reason == 'manual_exists' then
        TEO_apply_ai_override(item.mod_id, item.set_key, item.card_key, manual, manual_tree, item.payload, 'manual')
        return
    end
    if not applied and reason ~= 'unchanged' then return end
    AI_CARD_DONE = AI_CARD_DONE + 1
    save_ai_card_cache(item.mod_id, item.set_key, item.card_key, parsed, item.preserve_structure, dirty_mods)

    if type(item.payload) == 'table' and type(parsed) == 'table' then
        local src_name = term_from_value(item.payload.name)
        local dst_name = term_from_value(parsed.name)
        if src_name and dst_name then
            TEO_remember_term(src_name, dst_name)
        end
    end
end

ai_send_single = function(item, retry_layout)
    local request_cfg = TEO_get_ai_request_config()
    local prompt = build_ai_system_prompt(item.preserve_structure, item.payload_text)
    if retry_layout then
        prompt = prompt .. '\n上次译文的行数、行号或变量有误。逐行翻译，每行保留原有的 TEO 行号及 #数字# 变量。'
    end
    local request_spec, build_err = TEO_build_ai_request(
        request_cfg, prompt, item.payload_text
    )
    if not request_spec then
        PENDING_CARD_REQUESTS[item.card_id] = nil
        print("[TEOcean AI] 构建请求失败:", tostring(build_err), "Card:", tostring(item.card_id))
        return
    end

    if TEO_dbg_print then
        TEO_dbg_print("[TEOcean AI Manager] 发起 API 请求:", item.card_id, request_spec.provider, request_spec.url)
    end

    ai_enqueue_request(
        request_spec.url,
        { method = "POST", headers = request_spec.headers, data = json.encode(request_spec.body) },
        function(code, body, resp_headers)
            local ok, content, parse_err, parsed_data = TEO_parse_ai_response(request_spec.provider, code, body)
            if not ok then
                PENDING_CARD_REQUESTS[item.card_id] = nil
                print("[TEOcean AI] 请求或解析失败:", tostring(parse_err), "Code:", tostring(code), "Card:",
                    tostring(item.card_id))
                if TEO_dbg_print and parsed_data then
                    TEO_dbg_print("[TEOcean AI] 原始错误响应:", parsed_data)
                end
                return
            end

            local parsed_content, reason, detail = parse_ai_response(content, item.preserve_structure, item.expected_shape)
            if reason == 'layout' and not retry_layout and item.language == TEO_get_cur_language()
                and TEO.config.enable_ai_translation then
                return ai_send_single(item, true)
            end
            PENDING_CARD_REQUESTS[item.card_id] = nil
            if not parsed_content then
                print("[TEOcean AI] 翻译解析失败:", tostring(item.card_id), "原因:", detail or reason or '格式无效')
                return
            end

            if TEO_dbg_print then
                TEO_dbg_print("[TEO AI Manager] 翻译成功:", item.card_id, request_spec.provider, parsed_content)
                debug_ai_api_success(item.card_id, request_spec.provider, code, body, parsed_data, content,
                    parsed_content, item.preserve_structure)
            end

            ai_commit_translation(item, parsed_content)
        end,
        function(err)
            PENDING_CARD_REQUESTS[item.card_id] = nil
            TEO_dbg_print('[TEOcean AI] 请求未完成:', tostring(err), 'Card:', item.card_id)
        end,
        0, item.language
    )
end

local AI_BATCH_SYSTEM_SUFFIX = [[

### 批量模式
本次输入是一个 JSON 对象 {"cards":["...", "..."]}，数组每一项是一张卡牌的原文，格式固定为：
#NAME#
<卡牌名称>
#DESC#
<描述第一行>
<描述第二行>
你必须返回 {"cards":["...", ...]}，数组长度与顺序必须和输入完全一致。
每一项都是字符串，用 JSON 转义换行。只保留输入已有的 #NAME# 和 #DESC# 段，不要补充缺省段。
#NAME# 下面只放翻译后的卡牌名称（一行），#DESC# 下面按原文逐行放翻译后的描述，
描述的行数不要增加也不要减少。数组内不要输出对象或 content 字段。
]]

local function ai_decode_batch_list(content)
    if type(content) ~= 'string' or content == "" then return nil, '空响应' end
    local ok, data = decode_translation_json(content)
    if not ok then return nil, '译文 JSON 损坏' end
    if type(data) == 'table' then
        local list = data.cards or data
        if TEO_is_sequence_table(list) then return list end
    end
    return nil, '缺少 cards 数组'
end

local function release_batch(items)
    for _, item in ipairs(items) do
        PENDING_CARD_REQUESTS[item.card_id] = nil
    end
end

local ai_send_batch

-- 超时后只拆一次，最多三组。服务限流或不可用时不放大请求数量。
local function split_timed_out_batch(items)
    if not card_request_active(items[1].language) then return release_batch(items) end
    local size = math.ceil(#items / 3)
    print('[TEOcean AI] 批量超时，拆分重试，张数:', #items, '每组最多:', size)
    for first = 1, #items, size do
        local group = {}
        for i = first, math.min(first + size - 1, #items) do group[#group + 1] = items[i] end
        local ok, err
        if #group == 1 then
            ok, err = pcall(ai_send_single, group[1])
        else
            ok, err = pcall(ai_send_batch, group, true)
        end
        if not ok then
            release_batch(group)
            print('[TEOcean AI] 拆分请求失败:', tostring(err))
        end
    end
end

local function apply_batch_item(item, element, dirty_mods)
    local parsed, reason
    if type(element) == 'table' and type(element.content) == 'string' then
        element = element.content
    end
    if type(element) == 'string' and element:match('^%s*%{%s*"') then
        parsed, reason = parse_ai_response(element, false, item.expected_shape)
    elseif type(element) == 'string' then
        parsed, reason = normalize_card_translation(parse_marked_translation(element, item.has_name, item.has_text),
            item.expected_shape)
    elseif type(element) == 'table' and (element.name or element.text) then
        parsed, reason = normalize_card_translation(element, item.expected_shape)
    end
    if not parsed or (item.has_text and not TEO_loc_has_content({text = parsed.text}))
        or (item.has_name and not parsed.name) then
        ai_send_single(item, reason == 'layout')
        return
    end
    PENDING_CARD_REQUESTS[item.card_id] = nil
    ai_commit_translation(item, parsed, dirty_mods)
end

ai_send_batch = function(items, already_split)
    local request_cfg = TEO_get_ai_request_config()
    local batch_cfg = {}
    for k, v in pairs(request_cfg) do batch_cfg[k] = v end
    local per_card_tokens = tonumber(batch_cfg.max_output_tokens) or 2048
    batch_cfg.max_output_tokens = math.min(8192, math.max(per_card_tokens, #items * 600))

    local batch_body = { cards = {} }
    for i = 1, #items do
        batch_body.cards[i] = items[i].content
    end

    local encoded_batch = json.encode(batch_body)
    local request_spec, build_err = TEO_build_ai_request(
        batch_cfg,
        build_ai_system_prompt(true, encoded_batch) .. AI_BATCH_SYSTEM_SUFFIX,
        encoded_batch
    )
    if not request_spec then
        print("[TEOcean AI] 构建批量请求失败:", tostring(build_err))
        release_batch(items)
        return
    end

    if TEO_dbg_print then
        TEO_dbg_print("[TEOcean AI Manager] 发起批量请求:", #items, "张卡", request_spec.provider, request_spec.url)
    end

    ai_enqueue_request(
        request_spec.url,
        { method = "POST", headers = request_spec.headers, data = json.encode(request_spec.body) },
        function(code, body, resp_headers)
            if not card_request_active(items[1].language) then return release_batch(items) end
            local ok, content, parse_err, parsed_data = TEO_parse_ai_response(request_spec.provider, code, body)
            local list, detail
            if ok then list, detail = ai_decode_batch_list(content) end
            if not ok then
                print("[TEOcean AI] 批量请求失败:", tostring(parse_err), "Code:", tostring(code), "Cards:", #items)
                if TEO_dbg_print and parsed_data then
                    TEO_dbg_print("[TEOcean AI] 原始错误响应:", parsed_data)
                end
                if tonumber(code) ~= 200 then
                    if not already_split and (tonumber(code) == 408 or tonumber(code) == 504) then
                        split_timed_out_batch(items)
                    else
                        release_batch(items)
                    end
                    return
                end
            elseif not list or #list ~= #items then
                print('[TEOcean AI] 批量结果无效:', detail or ('数量不匹配 %d/%d'):format(#list, #items), '降级逐卡请求')
                list = nil
            end

            local dirty_mods = {}
            for i, item in ipairs(items) do
                local applied, err = pcall(apply_batch_item, item, list and list[i], dirty_mods)
                if not applied then
                    PENDING_CARD_REQUESTS[item.card_id] = nil
                    print('[TEOcean AI] 处理单卡异常:', item.card_id, tostring(err))
                end
            end
            -- 同一批次对每个 mod 只序列化、落盘一次。
            for mod_id in pairs(dirty_mods) do persist_ai_card_cache(mod_id) end
        end,
        function(err)
            if err == 'timeout' and not already_split then return split_timed_out_batch(items) end
            release_batch(items)
        end,
        1, items[1].language
    )
end

ai_batch_flush = function()
    local items = {}
    for _, item in ipairs(AI_BATCH_PENDING) do
        if card_request_active(item.language) then
            items[#items + 1] = item
        else
            PENDING_CARD_REQUESTS[item.card_id] = nil
        end
    end
    AI_BATCH_PENDING = {}
    batch_age, batch_quiet = 0, 0
    if #items == 0 then return end

    if TEO_dbg_print then
        TEO_dbg_print("[TEOcean AI Manager] 攒批结束，本次合并", #items, "张卡")
    end

    local ok, err
    if #items == 1 then
        ok, err = pcall(ai_send_single, items[1])
    else
        ok, err = pcall(ai_send_batch, items)
    end
    if not ok then
        release_batch(items)
        print('[TEOcean AI] 构建请求异常:', tostring(err))
    end
end

-- 游戏切场景会清空事件队列，暂停会停掉 TOTAL 时钟。用 Game:update 的真实
-- 帧间隔处理这两个短倒计时，避免丢失事件后整批请求或后续刷新永久卡住。
local stall_check = 0
local function update_translations(dt)
    if #AI_BATCH_PENDING > 0 then
        batch_age, batch_quiet = batch_age + dt, batch_quiet + dt
        if batch_quiet >= AI_BATCH_PROBE or batch_age >= AI_BATCH_WINDOW then ai_batch_flush() end
    end
    if AI_INFLIGHT > 0 then
        stall_check = stall_check + dt
        if stall_check >= 1 then
            stall_check = 0
            ai_release_stalled_slots()
        end
    end
    if refresh_remaining then
        refresh_remaining = refresh_remaining - dt
        if refresh_remaining <= 0 then
            local completed = LOC_REFRESH_CONTEXTS
            LOC_REFRESH_CONTEXTS, refresh_remaining = {}, nil
            refresh_hovered_card_popup(completed)
        end
    end
end

if Game and Game.update then
    local update_ref = Game.update
    Game.update = function(self, dt)
        local result = update_ref(self, dt)
        if refresh_remaining or #AI_BATCH_PENDING > 0 or AI_INFLIGHT > 0 then
            local ok, err = pcall(update_translations, dt)
            if not ok then print('[TEOcean AI] 更新翻译异常:', tostring(err)) end
        end
        return result
    end
end

function TEO_get_ai_queue_stats()
    return {
        queued = #AI_TASK_QUEUE,
        inflight = AI_INFLIGHT,
        max_concurrent = AI_MAX_CONCURRENT,
        completed = AI_COMPLETED,
        failed = AI_FAILED
    }
end

function TEO_get_card_activity()
    local pending = 0
    for _ in pairs(PENDING_CARD_REQUESTS) do
        pending = pending + 1
    end
    return {
        pending = pending,
        batched = #AI_BATCH_PENDING,
        queued = #AI_TASK_QUEUE,
        inflight = AI_INFLIGHT,
        completed = AI_CARD_DONE
    }
end

local AI_TEXT_BATCH_SUFFIX = [[

### 批量模式
输入是一个 JSON 对象 {"cards":["文本1","文本2", ...]}，每一项是一段游戏界面文本，
例如按钮名、选项名、提示语、计数文本、成就名、卡组名等。
你必须返回 {"cards":["译文1","译文2", ...]}，数组长度与顺序必须和输入完全一致，
逐项翻译成简体中文。不要合并、拆分或省略任何一项，数组内不要输出对象或 content 字段。
]]

function TEO_request_text_batch(texts, on_done, on_error)
    if type(texts) ~= 'table' or #texts == 0 then return false end
    if not https then return false end

    local request_cfg = TEO_get_ai_request_config()
    if not (TEO_has_required_ai_config and TEO_has_required_ai_config(request_cfg)) then
        return false
    end

    local batch_cfg = {}
    for k, v in pairs(request_cfg) do batch_cfg[k] = v end
    local base_tokens = tonumber(batch_cfg.max_output_tokens) or 2048
    batch_cfg.max_output_tokens = math.min(8192, math.max(base_tokens, #texts * 300))

    local text_payload = json.encode({ cards = texts })
    local request_spec, build_err = TEO_build_ai_request(
        batch_cfg,
        build_ai_system_prompt(true, text_payload) .. AI_TEXT_BATCH_SUFFIX,
        text_payload
    )
    if not request_spec then
        if on_error then pcall(on_error, tostring(build_err)) end
        return false
    end

    if TEO_dbg_print then
        TEO_dbg_print("[TEOcean AI Manager] 发起文本批量请求:", #texts, "项", request_spec.provider)
    end

    ai_enqueue_request(
        request_spec.url,
        { method = "POST", headers = request_spec.headers, data = json.encode(request_spec.body) },
        function(code, body, resp_headers)
            local ok, content, parse_err = TEO_parse_ai_response(request_spec.provider, code, body)
            local list = ok and ai_decode_batch_list(content) or nil
            if not list or #list ~= #texts then
                if on_error then pcall(on_error, tostring(parse_err or 'count mismatch')) end
                return
            end
            for i = 1, #list do
                if type(list[i]) ~= 'string' or list[i] == '' then
                    if on_error then pcall(on_error, 'non-string element') end
                    return
                end
            end
            if on_done then on_done(list) end
        end,
        function(err)
            if on_error then pcall(on_error, tostring(err)) end
        end,
        3
    )
    return true
end

--- 请求 AI 翻译（卡牌级别）
function TEO_request_ai_translation(source_payload, mod_id, set_key, card_key, preserve_structure, expected_shape,
                                    force_refresh)
    if source_payload == nil then return false end
    if not https then return false end
    if not mod_id or not set_key or not card_key then return false end
    force_refresh = force_refresh == true

    if preserve_structure == nil and type(source_payload) == 'table' and TEO_loc_translation_uses_tree then
        preserve_structure = TEO_loc_translation_uses_tree(source_payload)
    else
        preserve_structure = preserve_structure == true
    end

    if TEO_get_protected_manual_localization then
        local manual_loc, manual_is_tree, manual_source = TEO_get_protected_manual_localization(
            mod_id,
            set_key,
            card_key,
            { source_data = source_payload }
        )
        if manual_loc then
            if TEO_dbg_print then
                TEO_dbg_print("[TEOcean AI Manager] 检测到人工翻译，跳过 AI 请求:", manual_source, mod_id, set_key,
                    card_key)
            end
            TEO_apply_ai_override(mod_id, set_key, card_key, manual_loc, manual_is_tree, source_payload, 'manual')
            return false
        end
    end

    -- 生成卡片唯一标识
    local card_id = get_ai_card_id(mod_id, set_key, card_key)

    -- 1. 检查卡牌级缓存
    if not force_refresh then
        local cached, cached_is_tree = TEO_get_ai_card_translation(mod_id, set_key, card_key, source_payload)
        if cached then
            if TEO_dbg_print then TEO_dbg_print("[TEOcean AI Manager] 命中卡片缓存:", card_id) end
            TEO_apply_ai_override(mod_id, set_key, card_key, cached, cached_is_tree, source_payload, 'cache')
            return true
        end
    end

    -- 2. 检查队列（避免重复请求）
    if PENDING_CARD_REQUESTS[card_id] then
        if TEO_dbg_print then TEO_dbg_print("[TEOcean AI Manager] 请求已在队列中:", card_id) end
        return false
    end

    local request_cfg = TEO_get_ai_request_config()
    if not (TEO_has_required_ai_config and TEO_has_required_ai_config(request_cfg)) then
        print("[TEOcean AI] AI 配置不完整：请填写 API URL、Model、API Key")
        return false
    end

    local outbound = numbered_payload(source_payload)
    local request_payload, payload_err = encode_ai_source_payload(outbound)
    if not request_payload or request_payload == "" then
        if TEO_dbg_print then
            TEO_dbg_print("[TEOcean AI] 生成请求负载失败:", tostring(payload_err), mod_id, set_key, card_key)
        end
        return false
    end

    PENDING_CARD_REQUESTS[card_id] = true
    if TEO_dbg_print then
        TEO_dbg_print("[TEOcean AI Manager] 加入攒批队列:", card_id)
    end

    local batch_text, has_name, has_text
    if not preserve_structure and not (type(source_payload) == 'table' and source_payload.unlock) then
        batch_text, has_name, has_text = build_batch_card_text(outbound)
    end

    ai_batch_add({
        card_id = card_id,
        language = TEO_get_cur_language() or 'zh_CN',
        mod_id = mod_id,
        set_key = set_key,
        card_key = card_key,
        payload = source_payload,
        payload_text = request_payload,
        content = batch_text,
        has_name = has_name,
        has_text = has_text,
        preserve_structure = preserve_structure,
        expected_shape = expected_shape or source_payload,
    })
    return true
end

function TEO_get_cached_ai_translation(source_text)
    return AI_CACHE[get_text_hash(source_text)]
end

--- 获取所有有AI缓存的mod列表
function TEO_get_ai_cached_mods()
    if not TEO or not TEO.path then return {} end

    local cached_mods = {}
    local ai_dir = TEO.path .. 'impl/ai/'

    -- 检查AI缓存目录是否存在
    if not NFS.getInfo(ai_dir) then
        return cached_mods
    end

    -- 遍历impl/ai/下的所有子目录
    local mod_dirs = NFS.getDirectoryItems(ai_dir) or {}
    for _, mod_id in ipairs(mod_dirs) do
        local mod_path = ai_dir .. mod_id
        if NFS.getInfo(mod_path) and NFS.getInfo(mod_path).type == 'directory' then
            local lang = TEO_get_cur_language and TEO_get_cur_language() or 'zh_CN'
            local cache_file = mod_path .. '/' .. lang .. '.lua'
            local misc_file = mod_path .. '/misc_' .. lang .. '.lua'

            local card_count = 0
            if NFS.getInfo(cache_file) then
                local data = TEO_read_loc_file and TEO_read_loc_file(cache_file)
                if data and data.descriptions then
                    for _, set_data in pairs(data.descriptions) do
                        if type(set_data) == 'table' then
                            for _ in pairs(set_data) do
                                card_count = card_count + 1
                            end
                        end
                    end
                end
            end

            local misc_count = 0
            if NFS.getInfo(misc_file) then
                local data = TEO_read_loc_file and TEO_read_loc_file(misc_file)
                if type(data) == 'table' then
                    misc_count = #data
                end
            end

            if card_count > 0 or misc_count > 0 then
                local mod_name = mod_id
                for _, modInfo in ipairs(SMODS.mod_list or {}) do
                    if modInfo.id == mod_id then
                        mod_name = modInfo.name or mod_id
                        break
                    end
                end

                table.insert(cached_mods, {
                    id = mod_id,
                    name = mod_name,
                    card_count = card_count + misc_count,
                    cache_file = cache_file
                })
            end
        end
    end

    -- 按mod名称排序
    table.sort(cached_mods, function(a, b)
        return a.name < b.name
    end)

    return cached_mods
end

--- 清除单个mod的AI缓存
function TEO_clear_ai_cache_for_mod(mod_id)
    if not TEO or not TEO.path or not mod_id then return false end

    local mod_cache_dir = TEO.path .. 'impl/ai/' .. mod_id .. '/'
    local lang = TEO_get_cur_language and TEO_get_cur_language() or 'zh_CN'
    local cache_file = mod_cache_dir .. lang .. '.lua'
    local misc_file = mod_cache_dir .. 'misc_' .. lang .. '.lua'

    -- 删除内存缓存
    AI_CARD_CACHE[mod_id] = nil

    local misc_cleared = false
    if TEO_misc_clear_cache then
        local ok, result = pcall(TEO_misc_clear_cache, mod_id)
        misc_cleared = ok and result == true
    end

    local removed = false

    -- 删除磁盘缓存文件
    if NFS.getInfo(cache_file) then
        local ok, err = TEO_fs_call(NFS.remove, cache_file)
        if ok then
            removed = true
        else
            print('[TEOcean AI Cache] 删除Mod缓存失败:', mod_id, err)
        end
    end

    if NFS.getInfo(misc_file) then
        local ok, err = TEO_fs_call(NFS.remove, misc_file)
        if ok then
            removed = true
        else
            print('[TEOcean AI Cache] 删除杂项缓存失败:', mod_id, err)
        end
    end

    if removed or misc_cleared then
        print('[TEOcean AI Cache] 已清除Mod缓存:', mod_id)
    end
    return removed or misc_cleared
end

--- 清除所有AI缓存
function TEO_clear_all_ai_cache()
    if not TEO or not TEO.path then return false end

    local ai_dir = TEO.path .. 'impl/ai/'
    local cleared_count = 0

    -- 检查AI缓存目录是否存在
    if not NFS.getInfo(ai_dir) then
        print('[TEOcean AI Cache] AI缓存目录不存在')
        return false
    end

    -- 遍历所有mod的缓存目录
    local mod_dirs = NFS.getDirectoryItems(ai_dir) or {}
    for _, mod_id in ipairs(mod_dirs) do
        local mod_path = ai_dir .. mod_id
        if NFS.getInfo(mod_path) and NFS.getInfo(mod_path).type == 'directory' then
            -- 清除内存缓存
            AI_CARD_CACHE[mod_id] = nil

            -- 删除缓存文件
            local lang = TEO_get_cur_language and TEO_get_cur_language() or 'zh_CN'
            local cache_file = mod_path .. '/' .. lang .. '.lua'
            local misc_file = mod_path .. '/misc_' .. lang .. '.lua'
            local had_card = NFS.getInfo(cache_file) ~= nil
            local had_misc = NFS.getInfo(misc_file) ~= nil

            if TEO_misc_clear_cache then
                pcall(TEO_misc_clear_cache, mod_id)
            end

            if had_card or had_misc then
                cleared_count = cleared_count + 1
            end

            if had_card and NFS.getInfo(cache_file) then
                local ok, err = TEO_fs_call(NFS.remove, cache_file)
                if not ok then
                    print('[TEOcean AI Cache] 删除失败:', cache_file, err)
                end
            end

            if had_misc and NFS.getInfo(misc_file) then
                local ok, err = TEO_fs_call(NFS.remove, misc_file)
                if not ok then
                    print('[TEOcean AI Cache] 删除失败:', misc_file, err)
                end
            end
        end
    end

    print('[TEOcean AI Cache] 已清除', cleared_count, '个Mod的AI缓存')
    return cleared_count > 0
end
