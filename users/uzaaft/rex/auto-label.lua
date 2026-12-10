-- Auto-label unnamed Rex panes and tabs from OSC 7501 program status,
-- foreground processes, and working directories.
-- Run as: rex do --all ~/.config/rex/auto-label.lua
--
-- Manual renames are preserved: panes not named "shell" and tabs not matching
-- "Window <hex>" (or not matching the last label this script set) are skipped.

local TERMINAL = "com.superlogical.terminal"
local SHELL_FLAVOR = "com.superlogical.terminal.shell"
local MAX_LABEL = 34
local DEBOUNCE_SEC = 0.25

local SHELLS = {
    nu = true,
    zsh = true,
    bash = true,
    fish = true,
    sh = true,
    dash = true,
    ash = true,
}

local APP_ALIAS = {
    ["claude-code"] = "claude",
    antigravity = "agy",
}

local managed_blocks = {}
local managed_windows = {}
local pending_blocks = {}
local pending_windows = {}
local state_save_timer = nil

local state_dir = (os.getenv("XDG_STATE_HOME") or (os.getenv("HOME") .. "/.local/state")) .. "/rex"
local state_path = state_dir .. "/auto-label.json"

local function load_state()
    local f = io.open(state_path, "r")
    if not f then
        return
    end
    local text = f:read("*a")
    f:close()
    local decoded = rex.json.decode(text)
    if type(decoded) == "table" then
        if type(decoded.blocks) == "table" then
            managed_blocks = decoded.blocks
        end
        if type(decoded.windows) == "table" then
            managed_windows = decoded.windows
        end
    end
end

local function flush_state()
    state_save_timer = nil
    local encoded = rex.json.encode({
        blocks = managed_blocks,
        windows = managed_windows,
    })
    if not encoded then
        return
    end
    rex.exec({ "mkdir", "-p", "--", state_dir })
    local tmp = state_path .. ".tmp"
    local f = io.open(tmp, "w")
    if not f then
        return
    end
    f:write(encoded)
    f:close()
    os.rename(tmp, state_path)
end

local function save_state_soon()
    if state_save_timer then
        state_save_timer:cancel()
    end
    state_save_timer = rex.after(0.5, flush_state)
end

local function is_default_window_label(label)
    if label == nil or label == "" then
        return true
    end
    return label:match("^Window [0-9a-f]+$") ~= nil
        or label == "shell"
        or label == "Terminal"
end

local function is_default_block_label(label)
    return label == nil or label == "" or label == "shell"
end

local function normalize_proc_name(name)
    if name == nil or name == "" then
        return nil
    end
    name = name:match("([^/]+)$") or name
    name = name:gsub("^%-", "")
    local unwrapped = name:match("^%.(.+)%-wrapped$")
    if unwrapped then
        name = unwrapped
    end
    return APP_ALIAS[name] or name
end

local function url_decode(s)
    return (s:gsub("%%(%x%x)", function(hex)
        return string.char(tonumber(hex, 16))
    end))
end

local function dir_basename(path)
    if path == nil or path == "" then
        return nil
    end
    if path:match("^file://") then
        path = path:gsub("^file://[^/]*", "")
        path = url_decode(path)
    end
    path = path:gsub("/+$", "")
    if path == "" then
        return "/"
    end
    if path == os.getenv("HOME") then
        return "~"
    end
    return path:match("([^/]+)$") or path
end

local function clean_text(s)
    if s == nil or s == "" then
        return nil
    end
    -- Strip markdown links [text](url) -> text, emphasis, and backticks.
    s = s:gsub("%[([^%]]+)%]%([^%)]+%)", "%1")
    s = s:gsub("[`*_]", "")
    s = s:gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
    if s == "" then
        return nil
    end
    return s
end

local function truncate(s, max_len)
    if #s <= max_len then
        return s
    end
    local cut = max_len - 1
    -- Step back over UTF-8 continuation bytes (10xxxxxx) to avoid splitting a codepoint.
    while cut > 1 and (s:byte(cut) >= 128 and s:byte(cut) < 192) do
        cut = cut - 1
    end
    if cut > 1 and s:byte(cut) >= 192 then
        cut = cut - 1
    end
    return s:sub(1, cut):gsub("%s+$", "") .. "…"
end

local function pick_status(records)
    if type(records) ~= "table" or #records == 0 then
        return nil
    end
    local priority = { blocked = 4, error = 3, working = 2, done = 1, idle = 0 }
    local best, best_score = nil, -1
    for _, rec in ipairs(records) do
        local score = priority[rec.state] or -1
        if score > best_score then
            best, best_score = rec, score
        end
    end
    return best
end

local function compute_block_label(session_id, block_id)
    local proc = rex.block.call(TERMINAL, "process", {
        session_id = session_id,
        block_id = block_id,
    })
    local cwd = nil
    local fg_name = nil
    if proc then
        if proc.foreground then
            cwd = proc.foreground.cwd
            fg_name = normalize_proc_name(proc.foreground.name)
        end
        if (cwd == nil or cwd == "") and proc.child then
            cwd = proc.child.cwd
        end
    end
    if cwd == nil or cwd == "" then
        local pwd_res = rex.block.call(TERMINAL, "pwd", {
            session_id = session_id,
            block_id = block_id,
        })
        if pwd_res and pwd_res.pwd and pwd_res.pwd ~= "" then
            cwd = pwd_res.pwd
        end
    end
    local dir = dir_basename(cwd)

    local st = rex.block.call(TERMINAL, "program_status", {
        session_id = session_id,
        block_id = block_id,
    })
    local rec = st and pick_status(st.records) or nil
    if rec then
        local app = normalize_proc_name(rec.effective_app or rec.app or fg_name)
        local msg = clean_text(rec.title) or clean_text(rec.msg)
        -- Short titles/messages make great pane labels; long prose replies
        -- (such as full assistant summaries) are clearer as "app (dir)".
        if app and msg and #msg <= 56 and not msg:match("^Done ") then
            return truncate(app .. ": " .. msg, MAX_LABEL)
        elseif app and dir then
            local max_dir = math.max(8, MAX_LABEL - #app - 3)
            return app .. " (" .. truncate(dir, max_dir) .. ")"
        elseif app then
            return truncate(app, MAX_LABEL)
        end
    end

    if fg_name and not SHELLS[fg_name] then
        if dir then
            local max_dir = math.max(8, MAX_LABEL - #fg_name - 3)
            return fg_name .. " (" .. truncate(dir, max_dir) .. ")"
        end
        return truncate(fg_name, MAX_LABEL)
    end

    if dir then
        return truncate(dir, MAX_LABEL)
    end
    return nil
end

local function get_view(session_id)
    local view = rex.call("session.view", { session_id = session_id })
    if view ~= nil then
        return view
    end
    local attached = rex.call("session.attach", { session_id = session_id })
    return attached and attached.view or nil
end

local function find_window_for_block(view, block_id)
    for _, win in ipairs(view.windows or {}) do
        for _, layer in ipairs(win.layers or {}) do
            for _, blk in ipairs(layer.blocks or {}) do
                if blk.block_id == block_id then
                    return win, blk
                end
            end
        end
    end
    return nil, nil
end

local function update_window_label(session_id, win)
    if win == nil then
        return
    end
    local wid = win.window_id
    local current = win.label
    if not is_default_window_label(current) and managed_windows[wid] ~= current then
        return
    end

    local blocks = {}
    local focused_label = nil
    for _, layer in ipairs(win.layers or {}) do
        if layer.kind == "tiled" then
            for _, blk in ipairs(layer.blocks or {}) do
                table.insert(blocks, blk)
                if blk.block_id == win.focused_block_id then
                    focused_label = blk.label
                end
            end
        end
    end
    if #blocks == 0 then
        return
    end

    local base = focused_label or blocks[1].label
    if base == nil or base == "" or base == "shell" then
        return
    end

    local desired = base
    if #blocks > 1 then
        desired = truncate(base, MAX_LABEL - 5) .. " (+" .. (#blocks - 1) .. ")"
    end

    if desired ~= current then
        local ok = rex.call("session.set_window_label", {
            session_id = session_id,
            window_id = wid,
            label = desired,
        })
        if ok ~= nil then
            managed_windows[wid] = desired
            save_state_soon()
        end
    else
        managed_windows[wid] = current
    end
end

local function refresh_block(session_id, block_id)
    local view = get_view(session_id)
    if view == nil then
        return
    end
    local win, blk = find_window_for_block(view, block_id)
    if blk == nil or blk.flavor ~= SHELL_FLAVOR then
        return
    end

    local current = blk.label
    if is_default_block_label(current) or managed_blocks[block_id] == current then
        local desired = compute_block_label(session_id, block_id)
        if desired and desired ~= current then
            local ok = rex.call("session.set_block_label", {
                session_id = session_id,
                block_id = block_id,
                label = desired,
            })
            if ok ~= nil then
                managed_blocks[block_id] = desired
                blk.label = desired
                save_state_soon()
            end
        elseif desired then
            managed_blocks[block_id] = current
        end
    end

    update_window_label(session_id, win)
end

local function schedule_block(session_id, block_id)
    if session_id == nil or block_id == nil then
        return
    end
    local prev = pending_blocks[block_id]
    if prev then
        prev:cancel()
    end
    pending_blocks[block_id] = rex.after(DEBOUNCE_SEC, function()
        pending_blocks[block_id] = nil
        refresh_block(session_id, block_id)
    end)
end

local function schedule_window(session_id, window_id)
    if session_id == nil or window_id == nil then
        return
    end
    local prev = pending_windows[window_id]
    if prev then
        prev:cancel()
    end
    pending_windows[window_id] = rex.after(DEBOUNCE_SEC, function()
        pending_windows[window_id] = nil
        local view = get_view(session_id)
        if view == nil then
            return
        end
        for _, win in ipairs(view.windows or {}) do
            if win.window_id == window_id then
                update_window_label(session_id, win)
                return
            end
        end
    end)
end

local function sync_session(session_id)
    local view = get_view(session_id)
    if view == nil then
        return
    end
    for _, win in ipairs(view.windows or {}) do
        for _, layer in ipairs(win.layers or {}) do
            for _, blk in ipairs(layer.blocks or {}) do
                if blk.flavor == SHELL_FLAVOR then
                    local current = blk.label
                    if is_default_block_label(current) or managed_blocks[blk.block_id] == current then
                        local desired = compute_block_label(session_id, blk.block_id)
                        if desired and desired ~= current then
                            local ok = rex.call("session.set_block_label", {
                                session_id = session_id,
                                block_id = blk.block_id,
                                label = desired,
                            })
                            if ok ~= nil then
                                managed_blocks[blk.block_id] = desired
                                blk.label = desired
                                save_state_soon()
                            end
                        elseif desired then
                            managed_blocks[blk.block_id] = current
                        end
                    end
                end
            end
        end
        update_window_label(session_id, win)
    end
end

load_state()

-- Initial pass over all existing sessions.
local listed = rex.call("session.list")
if listed and listed.sessions then
    for _, s in ipairs(listed.sessions) do
        sync_session(s.session_id)
    end
    flush_state()
end

-- Subscribe to block, window, and session events.
local function on_block_change(ctx)
    schedule_block(ctx.session_id, ctx.block_id)
end

rex.on("terminal.program_status_changed", on_block_change)
rex.on("terminal.program_status_removed", on_block_change)
rex.on("terminal.process_changed", on_block_change)
rex.on("terminal.pwd_changed", on_block_change)

rex.on("block_created", function(ctx, ev)
    schedule_block(ctx.session_id, ev.block_id)
end)

rex.on("block_closed", function(ctx, ev)
    if ev.block_id then
        managed_blocks[ev.block_id] = nil
        save_state_soon()
        if pending_blocks[ev.block_id] then
            pending_blocks[ev.block_id]:cancel()
            pending_blocks[ev.block_id] = nil
        end
    end
    local view = get_view(ctx.session_id)
    if view then
        for _, win in ipairs(view.windows or {}) do
            schedule_window(ctx.session_id, win.window_id)
        end
    end
end)

rex.on("window_label_changed", function(_, ev)
    if ev.window_id and managed_windows[ev.window_id] ~= ev.label then
        -- User renamed this window manually; stop managing it.
        managed_windows[ev.window_id] = nil
        save_state_soon()
    end
end)

rex.on("window_closed", function(_, ev)
    if ev.window_id then
        managed_windows[ev.window_id] = nil
        save_state_soon()
        if pending_windows[ev.window_id] then
            pending_windows[ev.window_id]:cancel()
            pending_windows[ev.window_id] = nil
        end
    end
end)

rex.on("session_created", function(_, ev)
    if ev.session and ev.session.session_id then
        local sid = ev.session.session_id
        rex.after(DEBOUNCE_SEC, function()
            sync_session(sid)
        end)
    end
end)
