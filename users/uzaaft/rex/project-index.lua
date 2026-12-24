-- Indexes the projects on every other Rex host into the cache that the
-- Open Project picker in init.lua reads.
--
--   rex do ~/.config/rex/project-index.lua                # every host, once
--   rex do ~/.config/rex/project-index.lua host=LABEL     # one host, once
--   rex do ~/.config/rex/project-index.lua every=300      # keep refreshing
--
-- A host that fails keeps its last projects, with the error beside them.

local projects = require("projects")

local function refresh(only)
    local cache = projects.read_cache()
    local hosts = {}
    for _, label in ipairs(rex.servers()) do
        hosts[label] = cache.hosts[label] or {}
        if only == nil or only == label then
            local ok, entry, err = pcall(projects.scan_remote, label)
            if not ok then
                entry, err = nil, entry
            end
            if entry then
                entry.updated_at = os.time()
                hosts[label] = entry
            else
                hosts[label].error = tostring(err)
                hosts[label].failed_at = os.time()
                rex.log("warn", "project index: " .. label .. ": " .. tostring(err))
            end
        end
    end
    -- Hosts no longer in the configuration drop out of the cache.
    cache.hosts = hosts
    projects.write_cache(cache)
end

refresh(rex.args.host)

local every = tonumber(rex.args.every)
if every then
    rex.every(every, function()
        refresh(rex.args.host)
    end)
end
