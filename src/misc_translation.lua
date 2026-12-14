local TEO = SMODS.current_mod

if not TEO then
    TEO = TEO_get_mod and TEO_get_mod() or nil
end

local MISC_CHUNK = 12
local MISC_MAX_ENTRIES = 1200
local MISC_SETTLE = 0.6
local MISC_CHUNK_TIMEOUT = 200
local MISC_SWEEP_RUNTIME = true

local MISC_CACHE = {}
local MISC_JOB = {
    running = false,
    mod_id = nil,
    next_mod = nil,
    entries = nil,
    cursor = 1,
    total = 0,
    done = 0,
    failed = 0,
    started_at = nil,
    finished_at = nil,
    chunk_at = nil,
    last_error = nil
}

local function now()
    return G and G.TIMERS and G.TIMERS.REAL or os.time()
end

local function copy_path(path)
    local out = {}
    for i = 1, #path do out[i] = path[i] end
    return out
end

local function path_key(path)
    local parts = {}
    for i = 1, #path do parts[i] = tostring(path[i]) end
    return table.concat(parts, '\1')
end

-- *_parsed 是引擎生成的渲染数据，不是新的待译条目（旧缓存也可能含有它）。
local function is_misc_path(path)
    return type(path) == 'table' and path[1] == 'misc' and type(path[2]) == 'string'
        and not path[2]:match('_parsed$') and path[3] ~= nil
end

local function get_target_mod(mod_id)
    for _, m in ipairs(SMODS.mod_list or {}) do
        if m.id == mod_id then return m end
    end
    return nil
end

local function cache_file(mod_id)
    if not TEO or not TEO.path then return nil end
    local lang = TEO_get_cur_language and TEO_get_cur_language() or 'zh_CN'
    return TEO.path .. 'impl/ai/' .. mod_id .. '/misc_' .. lang .. '.lua'
end

local function load_cache(mod_id)
    local path = cache_file(mod_id)
    if MISC_CACHE[mod_id] and MISC_CACHE[mod_id].path == path then return MISC_CACHE[mod_id] end
    local store = { list = {}, index = {}, path = path }

    if path and NFS.getInfo(path) and TEO_read_loc_file then
        local ok, loaded = pcall(TEO_read_loc_file, path)
        if ok and type(loaded) == 'table' then
            for _, item in ipairs(loaded) do
                if type(item) == 'table' and is_misc_path(item.path) and type(item.text) == 'string' then
                    store.list[#store.list + 1] = {
                        path = copy_path(item.path),
                        text = item.text,
                        src = type(item.src) == 'string' and item.src or nil
                    }
                    store.index[path_key(item.path)] = #store.list
                end
            end
        end
    end

    MISC_CACHE[mod_id] = store
    return store
end

local function save_cache(mod_id)
    local path = cache_file(mod_id)
    if not path or not TEO or not TEO.path then return false end
    local store = MISC_CACHE[mod_id]
    if not store or store.path ~= path then return false end

    local dir = TEO.path .. 'impl/ai/' .. mod_id .. '/'
    local root = TEO.path .. 'impl/ai/'
    if not NFS.getInfo(root) then
        TEO_fs_call(NFS.createDirectory, root)
    end
    if not NFS.getInfo(dir) then
        TEO_fs_call(NFS.createDirectory, dir)
    end

    local body = TEO_table_to_lua(store.list, '')
    local ok = TEO_fs_call(NFS.write, path, 'return ' .. body .. '\n')
    return ok == true
end

local function read_source_misc(mod_id)
    local target = get_target_mod(mod_id)
    if not target or not target.path or not TEO_read_orig_source then return nil end
    local ok, source = pcall(TEO_read_orig_source, target)
    if not ok or type(source) ~= 'table' then return nil end
    local misc = source.misc
    if type(misc) ~= 'table' then return nil end
    return misc
end

local function collect_strings(node, path, out)
    if #out >= MISC_MAX_ENTRIES then return end

    if type(node) == 'string' then
        if node ~= '' and is_misc_path(path) then
            out[#out + 1] = { path = copy_path(path), text = node }
        end
        return
    end

    if type(node) ~= 'table' then return end

    for k, v in pairs(node) do
        if type(k) == 'number' or (type(k) == 'string' and not (#path == 1 and k:match('_parsed$'))) then
            path[#path + 1] = k
            collect_strings(v, path, out)
            path[#path] = nil
        end
    end
end

local function get_runtime_value(path)
    if not G or not G.localization then return nil end
    local node = G.localization
    for i = 1, #path do
        if type(node) ~= 'table' then return nil end
        node = node[path[i]]
    end
    return node
end

local function has_cjk(text)
    for i = 1, #text do
        local b = text:byte(i)
        if b >= 0xE4 and b <= 0xE9 then return true end
    end
    return false
end

local function looks_untranslated(text)
    if type(text) ~= 'string' or #text < 3 then return false end
    if has_cjk(text) then return false end
    return text:find('%a') ~= nil
end

-- 与 init_localization 保持一致，只重建被修改的条目，不重跑所有模组的初始化。
local function sync_parsed_misc(path)
    local category, key = path[2], path[3]
    local loc = G.localization
    local owner
    if category == 'v_dictionary' or category == 'v_text' then
        owner = loc.misc
    elseif category == 'tutorial' or category == 'quips' then
        owner = loc
    else
        return
    end
    local value = loc.misc[category][key]
    local field = category .. '_parsed'
    owner[field] = owner[field] or {}
    if type(value) == 'string' then
        owner[field][key] = loc_parse_string(value)
    else
        local parsed = {}
        if category ~= 'v_text' then parsed.multi_line = true end
        for i, line in ipairs(value) do parsed[i] = TEO_parse_loc_line(line) end
        owner[field][key] = parsed
    end
end

local function set_runtime_value(path, value)
    if not G or not G.localization or not is_misc_path(path) then return false end
    local node = G.localization
    for i = 1, #path - 1 do
        local key = path[i]
        if node[key] == nil then node[key] = {} end
        if type(node[key]) ~= 'table' then return false end
        node = node[key]
    end
    if type(node[path[#path]]) == 'table' then return false end
    node[path[#path]] = value
    sync_parsed_misc(path)
    return true
end

local function apply_cached(mod_id)
    local store = load_cache(mod_id)
    local applied = 0
    for i = 1, #store.list do
        local item = store.list[i]
        local current = get_runtime_value(item.path)
        if current == item.text or current == nil or current == item.src then
            if set_runtime_value(item.path, item.text) and current ~= item.text then applied = applied + 1 end
        end
    end
    return applied
end

local function collect_runtime_extra(pending, seen)
    if not MISC_SWEEP_RUNTIME then return end

    local lang = TEO_get_cur_language and TEO_get_cur_language() or ''
    if not tostring(lang):match('^zh') then return end

    local misc = G and G.localization and G.localization.misc
    if type(misc) ~= 'table' then return end

    local raw = {}
    collect_strings(misc, { 'misc' }, raw)

    for i = 1, #raw do
        if #pending >= MISC_MAX_ENTRIES then return end
        local entry = raw[i]
        local key = path_key(entry.path)
        if not seen[key] and looks_untranslated(entry.text) then
            pending[#pending + 1] = entry
            seen[key] = true
        end
    end
end

local function build_pending(mod_id)
    local store = load_cache(mod_id)
    local seen = {}
    for key, index in pairs(store.index) do
        local cached = store.list[index]
        if get_runtime_value(cached.path) == cached.text then seen[key] = true end
    end

    local pending = {}

    local misc = read_source_misc(mod_id)
    if misc then
        local raw = {}
        collect_strings(misc, { 'misc' }, raw)
        for i = 1, #raw do
            if #pending >= MISC_MAX_ENTRIES then break end
            local entry = raw[i]
            local key = path_key(entry.path)
            if not seen[key] then
                local current = get_runtime_value(entry.path)
                if current == entry.text or current == nil then
                    pending[#pending + 1] = entry
                    seen[key] = true
                end
            end
        end
    end

    collect_runtime_extra(pending, seen)
    return pending
end

local finish_job
local run_chunk

finish_job = function()
    local finished_mod = MISC_JOB.mod_id
    MISC_JOB.running = false
    MISC_JOB.finished_at = now()
    MISC_JOB.chunk_at = nil
    MISC_JOB.entries = nil

    if finished_mod then
        save_cache(finished_mod)
    end

    if TEO_save_terms then
        pcall(TEO_save_terms)
    end

    local next_mod = MISC_JOB.next_mod
    MISC_JOB.next_mod = nil
    if next_mod and next_mod ~= finished_mod then
        MISC_JOB.mod_id = nil
        TEO_misc_translate_mod(next_mod)
    end
end

run_chunk = function()
    if not MISC_JOB.running then return end
    local entries = MISC_JOB.entries or {}
    if MISC_JOB.cursor > #entries then
        finish_job()
        return
    end

    local from = MISC_JOB.cursor
    local to = math.min(from + MISC_CHUNK - 1, #entries)
    local texts = {}
    for i = from, to do
        texts[#texts + 1] = entries[i].text
    end

    MISC_JOB.chunk_at = now()

    local mod_id = MISC_JOB.mod_id
    local function is_current_chunk()
        return MISC_JOB.running and MISC_JOB.entries == entries and MISC_JOB.cursor == from
            and MISC_JOB.path == cache_file(mod_id)
    end
    local started = TEO_request_text_batch and TEO_request_text_batch(texts, function(results)
        if not is_current_chunk() then return end
        local store = load_cache(mod_id)
        for i = from, to do
            local entry = entries[i]
            local translated = results[i - from + 1]
            local current = get_runtime_value(entry.path)
            if type(translated) == 'string' and translated ~= '' and (current == nil or current == entry.text)
                and set_runtime_value(entry.path, translated) then
                local key = path_key(entry.path)
                local index = store.index[key] or #store.list + 1
                store.list[index] = {
                    path = copy_path(entry.path),
                    text = translated,
                    src = entry.text
                }
                store.index[key] = index
                MISC_JOB.done = MISC_JOB.done + 1

                if TEO_remember_term and #entry.text <= 32 then
                    TEO_remember_term(entry.text, translated)
                end
            else
                MISC_JOB.failed = MISC_JOB.failed + 1
            end
        end
        save_cache(mod_id)
        MISC_JOB.cursor = to + 1
        run_chunk()
    end, function(err)
        if not is_current_chunk() then return end
        MISC_JOB.failed = MISC_JOB.failed + (to - from + 1)
        MISC_JOB.last_error = tostring(err)
        MISC_JOB.cursor = to + 1
        run_chunk()
    end)

    if not started and is_current_chunk() then
        MISC_JOB.failed = MISC_JOB.failed + (to - from + 1)
        MISC_JOB.last_error = 'request not started'
        finish_job()
    end
end

function TEO_misc_translate_mod(mod_id, force)
    if not mod_id or mod_id == 'base' then return false end

    local mod = TEO_get_mod and TEO_get_mod() or TEO
    if not (mod and mod.config and mod.config.enable_ai_translation) then return false end

    if MISC_JOB.running then
        if MISC_JOB.mod_id ~= mod_id then
            MISC_JOB.next_mod = mod_id
        end
        return false
    end

    if force then
        MISC_CACHE[mod_id] = nil
        local path = cache_file(mod_id)
        if path and NFS.getInfo(path) then
            TEO_fs_call(NFS.remove, path)
        end
    end

    apply_cached(mod_id)

    local pending = build_pending(mod_id)
    if #pending == 0 then return false end

    MISC_JOB.running = true
    MISC_JOB.mod_id = mod_id
    MISC_JOB.path = cache_file(mod_id)
    MISC_JOB.entries = pending
    MISC_JOB.cursor = 1
    MISC_JOB.total = #pending
    MISC_JOB.done = 0
    MISC_JOB.failed = 0
    MISC_JOB.started_at = now()
    MISC_JOB.finished_at = nil
    MISC_JOB.chunk_at = nil
    MISC_JOB.last_error = nil

    if TEO_dbg_print then
        TEO_dbg_print('[TEOcean Misc] 开始后台翻译:', mod_id, '条目:', #pending)
    end

    run_chunk()
    return true
end

function TEO_misc_get_progress()
    return {
        running = MISC_JOB.running,
        mod_id = MISC_JOB.mod_id,
        total = MISC_JOB.total,
        done = MISC_JOB.done,
        failed = MISC_JOB.failed,
        started_at = MISC_JOB.started_at,
        finished_at = MISC_JOB.finished_at,
        last_error = MISC_JOB.last_error
    }
end

function TEO_misc_apply_cached(mod_id)
    if not mod_id then return 0 end
    return apply_cached(mod_id)
end

function TEO_misc_clear_cache(mod_id)
    if not mod_id then return false end

    local store = load_cache(mod_id)
    if store then
        for i = 1, #store.list do
            local item = store.list[i]
            if item.src and get_runtime_value(item.path) == item.text then
                set_runtime_value(item.path, item.src)
            end
        end
    end

    MISC_CACHE[mod_id] = nil

    if MISC_JOB.running and MISC_JOB.mod_id == mod_id then
        MISC_JOB.running = false
        MISC_JOB.entries = nil
        MISC_JOB.finished_at = now()
    end

    local path = cache_file(mod_id)
    if not path or not NFS.getInfo(path) then return false end

    local ok = TEO_fs_call(NFS.remove, path)
    return ok == true
end

local last_active_mod = nil
local last_active_at = 0
local last_language

function TEO_misc_poll_active_mod(dt)
    if not G then return end
    local language = TEO_get_cur_language() or 'zh_CN'
    if language ~= last_language then
        last_language, last_active_mod, last_active_at = language, nil, 0
        if MISC_JOB.running and MISC_JOB.path ~= cache_file(MISC_JOB.mod_id) then
            MISC_JOB.running, MISC_JOB.entries, MISC_JOB.next_mod = false, nil, nil
            MISC_JOB.finished_at = now()
        end
    end

    if MISC_JOB.running and MISC_JOB.chunk_at and (now() - MISC_JOB.chunk_at) > MISC_CHUNK_TIMEOUT then
        MISC_JOB.failed = MISC_JOB.failed + math.max(0, MISC_JOB.total - MISC_JOB.done - MISC_JOB.failed)
        MISC_JOB.last_error = 'timeout'
        finish_job()
    end

    local active = G.ACTIVE_MOD_UI
    local active_id = active and active.id or nil
    local t = now()

    if not active_id then
        last_active_mod = nil
        return
    end

    if active_id == last_active_mod then return end
    if t - last_active_at < MISC_SETTLE then return end

    last_active_mod = active_id
    last_active_at = t
    TEO_misc_translate_mod(active_id)
end

if Game and Game.update and not TEO_misc_update_hooked then
    TEO_misc_update_hooked = true
    local update_ref = Game.update
    Game.update = function(self, dt)
        local result = update_ref(self, dt)
        local ok, err = pcall(TEO_misc_poll_active_mod, dt)
        if not ok and TEO_dbg_print then
            TEO_dbg_print('[TEOcean Misc] 轮询异常:', tostring(err))
        end
        return result
    end
end
