local addon, UF = ...
-- Key events (scans, comparisons, price choices, saves, errors) are kept for
-- the last few sessions. Routine progress lines share the same chronological
-- log but are capped separately, so one long scan cannot push out history.
local sessionsKept = 5
local progressKept = 300
local limit = 2000
local progressMark = "] · "
local db, counts, started, progressCount

local function sessionOf(entry)
    return tonumber(entry:match("%[session=(%d+)"))
end

local function isProgress(entry)
    return entry:find(progressMark,1,true) ~= nil
end

function UF.startLog(saved)
    db, counts, started = saved, {}, GetTime()
    db.log = type(db.log) == "table" and db.log or {}
    db.logSession = (tonumber(db.logSession) or 0) + 1
    -- Forget sessions older than the last few. Entries from before sessions
    -- were numbered stay until the size limit removes them.
    local kept, oldest = {}, db.logSession - sessionsKept + 1
    progressCount = 0
    for _, entry in ipairs(db.log) do
        local session = sessionOf(entry)
        if not session or session >= oldest then
            kept[#kept+1] = entry
            if isProgress(entry) then progressCount = progressCount+1 end
        end
    end
    db.log = kept
    local metadata = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
    local version = metadata and metadata(addon,"Version") or "unknown"
    local client, build, _, interface
    if GetBuildInfo then client, build, _, interface = GetBuildInfo() end
    UF.log(nil,"Session started","addon=%s client=%s build=%s interface=%s",version,
        tostring(client),tostring(build),tostring(interface))
end

function UF.context(parent, kind)
    counts[kind] = (counts[kind] or 0) + 1
    return (parent and parent .. " " or "") .. kind .. "=" .. counts[kind]
end

local function append(progress, context, event, detail, ...)
    if not db then return end
    local prefix = ("%s +%.3fs [session=%d%s%s%s"):format(date("%Y-%m-%d %H:%M:%S"),
        GetTime()-started, db.logSession, context and " " .. context or "",
        progress and progressMark or "] ", event)
    local entries = db.log
    entries[#entries+1] = detail and prefix .. " | " .. detail:format(...) or prefix
    if progress then
        progressCount = progressCount+1
        -- Drop the oldest progress line. Key events are never removed here.
        if progressCount > progressKept then
            for i, entry in ipairs(entries) do
                if isProgress(entry) then
                    table.remove(entries,i)
                    progressCount = progressCount-1
                    break
                end
            end
        end
    end
    while #entries > limit do
        if isProgress(table.remove(entries,1)) then progressCount = progressCount-1 end
    end
end

-- A key event: kept for the last few sessions.
function UF.log(context, event, detail, ...)
    append(false, context, event, detail, ...)
end

-- A routine progress line: only the newest few hundred are kept.
function UF.progress(context, event, detail, ...)
    append(true, context, event, detail, ...)
end

function UF.logText()
    if not db or #db.log == 0 then return "No diagnostic entries yet." end
    return table.concat(db.log,"\n")
end

function UF.trace(err, thread)
    local message = tostring(err)
    local stack
    if debugstack then
        if thread then stack = debugstack(thread,1,16,4) else stack = debugstack(2,16,4) end
    elseif debug and debug.traceback then
        if thread then stack = debug.traceback(thread) else stack = debug.traceback("",2) end
    end
    return message .. (stack and "\n" .. stack or "")
end

function UF.errorMessage(trace)
    return trace:match("^[^\r\n]+") or "Unknown error"
end
