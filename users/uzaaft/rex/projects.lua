-- Project index shared by init.lua and project-index.lua.
--
-- Projects are checkouts under ~/repositories/HOST/OWNER/REPO (or $GIT_PATH)
-- on every Rex host. The local machine is scanned live on each pick. Other
-- hosts are scanned by project-index.lua, which runs a hidden terminal on each
-- host and saves the results here, so the picker never waits on the network.

local M = {}

local cache_dir = (os.getenv("XDG_CACHE_HOME") or (os.getenv("HOME") .. "/.cache")) .. "/rex"
M.cache_path = cache_dir .. "/projects.json"

-- Prints the project root, one project per line, and an end marker, so a
-- reader can tell a complete listing from a cut-off one. Secondary workspaces
-- of a non-colocated jj repo have only .jj.
M.scan_command = [[
root="${GIT_PATH:-$HOME/repositories}"
root="${root%/}"
printf '@@ROOT %s\n' "$root"
find "$root" -mindepth 2 -maxdepth 5 \( -name .git -o -name .jj \) -prune -print 2>/dev/null |
  sed 's|/[^/]*$||' | sort -u | sed 's/^/@@P /'
echo @@END
]]

-- The root and project directories in scan_command's output, or nil and an
-- error when the output is incomplete.
function M.parse(text)
    local root, dirs, complete = nil, {}, false
    for line in text:gmatch("[^\r\n]+") do
        local tag, value = line:match("^@@(%u+) ?(.*)$")
        if tag == "ROOT" then
            root = value
        elseif tag == "P" then
            table.insert(dirs, value)
        elseif tag == "END" then
            complete = true
        end
    end
    if not complete then
        return nil, "incomplete project listing"
    end
    return { root = root, projects = dirs }
end

function M.scan_local()
    local result, err = rex.exec({ "/bin/sh", "-c", M.scan_command }, { timeout = 10 })
    if result == nil then
        return nil, err
    end
    if not result.ok then
        return nil, result.stderr ~= "" and result.stderr or ("exited with " .. result.code)
    end
    return M.parse(result.stdout)
end

-- Scans host LABEL through a hidden terminal in one of its sessions, the way
-- rex.exec.session does for the current session. Scripts only: it needs rex.sleep.
function M.scan_remote(label, timeout)
    local server = rex.server(label)
    local list, err = server.call("session.list")
    if list == nil then
        return nil, err
    end
    local session = list.sessions and list.sessions[1]
    if session == nil then
        return nil, "no session to scan from"
    end

    -- Creating a block needs a connection attached to its session.
    local session_id = session.session_id
    local _, attach_err = server.call("session.attach", { session_id = session_id })
    if attach_err ~= nil then
        return nil, attach_err
    end
    local block, block_err = server.call("session.new_block", {
        session_id = session_id,
        flavor = "com.superlogical.terminal.shell",
        label = "project-index",
        options = {
            shell = "none",
            command = { "/bin/sh", "-c", M.scan_command },
            exit = { on_completion = false },
            size = { columns = 500, rows = 50 },
        },
    })
    if block == nil then
        server.call("session.detach", { session_id = session_id })
        return nil, block_err
    end

    local function method(name, args)
        return server.call("block.method", {
            session_id = session_id,
            block_id = block.block_id,
            method = name,
            args = args or {},
        })
    end

    local result, scan_err
    local deadline = os.time() + (timeout or 30)
    while true do
        local process = method("process")
        local exit = process and process.last_exit
        if exit ~= nil then
            if exit.exit_code ~= 0 then
                scan_err = "scan exited with " .. tostring(exit.exit_code)
            else
                local formatted, format_err = method("format", { trim = true, unwrap = true })
                if formatted == nil then
                    scan_err = format_err
                else
                    result, scan_err = M.parse(formatted.content or "")
                end
            end
            break
        end
        if os.time() >= deadline then
            scan_err = "scan timed out"
            break
        end
        rex.sleep(0.1)
    end

    server.call("block.close", { session_id = session_id, block_id = block.block_id })
    server.call("session.detach", { session_id = session_id })
    return result, scan_err
end

-- The cached index: { hosts = { [label] = { root, projects, updated_at, error } } }.
function M.read_cache()
    local file = io.open(M.cache_path, "r")
    if file == nil then
        return { hosts = {} }
    end
    local text = file:read("*a")
    file:close()
    local ok, cache = pcall(rex.json.decode, text)
    if not ok or type(cache) ~= "table" or type(cache.hosts) ~= "table" then
        return { hosts = {} }
    end
    return cache
end

function M.write_cache(cache)
    rex.exec({ "mkdir", "-p", cache_dir })
    local tmp = M.cache_path .. ".tmp"
    local file = assert(io.open(tmp, "w"))
    file:write((rex.json.encode(cache)))
    file:close()
    assert(os.rename(tmp, M.cache_path))
end

return M
