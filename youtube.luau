--!nonstrict

local MAX_RESULTS = 5

local EXAMPLE = "ambient coding"
local current
local pendingThumbnails = {}

local function trim(value)
    return (value:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function shellQuote(value)
    return "'" .. value:gsub("'", "'\\''") .. "'"
end

local function formatDuration(seconds)
    if type(seconds) ~= "number" or seconds < 0 then
        return nil
    end
    local wholeSeconds = math.floor(seconds)
    local hours = math.floor(wholeSeconds / 3600)
    local minutes = math.floor((wholeSeconds % 3600) / 60)
    local remainingSeconds = wholeSeconds % 60
    if hours > 0 then
        return string.format("%d:%02d:%02d", hours, minutes, remainingSeconds)
    end
    return string.format("%d:%02d", minutes, remainingSeconds)
end

local function formatViews(count)
    if type(count) ~= "number" or count < 0 then return nil end
    if count < 1000 then return noctalia.trp("views", count) end
    local divisor, unit = 1000, "K"
    if count >= 999950000 then
        divisor, unit = 1000000000, "B"
    elseif count >= 999950 then
        divisor, unit = 1000000, "M"
    end
    local number = string.format("%.1f", count / divisor):gsub("%.0$", "")
    return noctalia.tr("compactViews", { views = number .. unit })
end

local function formatAge(video)
    local timestamp = video.timestamp
    if type(timestamp) ~= "number" and type(video.upload_date) == "string" then
        local y, m, d = video.upload_date:match("^(%d%d%d%d)(%d%d)(%d%d)$")
        if y then
            timestamp = os.time({ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 0 })
        end
    end
    if type(timestamp) ~= "number" or timestamp <= 0 then return nil end
    local days = math.floor((os.time() - timestamp) / 86400)
    if days < 0 then return nil end
    if days == 0 then return noctalia.tr("age.today") end
    if days >= 365 then return noctalia.tr("age.years", { n = math.floor(days / 365) }) end
    if days >= 30 then return noctalia.tr("age.months", { n = math.floor(days / 30) }) end
    if days >= 7 then return noctalia.tr("age.weeks", { n = math.floor(days / 7) }) end
    return noctalia.tr("age.days", { n = days })
end

local function subtitleFor(video)
    local channel = type(video.channel) == "string" and trim(video.channel) or ""
    if channel == "" and type(video.uploader) == "string" then
        channel = trim(video.uploader)
    end
    local parts = {}
    if channel ~= "" then table.insert(parts, (channel:gsub("%s+", " "))) end
    local duration = formatDuration(video.duration)
    local views = formatViews(video.view_count)
    local age = formatAge(video)
    if duration then table.insert(parts, duration) end
    if views then table.insert(parts, views) end
    if age then table.insert(parts, age) end
    return table.concat(parts, " · ")
end

-- mqdefault is already 16:9. The launcher's square icon slot contains it
-- without stretching or the baked-in bars of the 4:3 hqdefault image.
local function downloadThumbnail(id, path)
    pendingThumbnails[id] = true
    local started = noctalia.download("https://i.ytimg.com/vi/" .. id .. "/mqdefault.jpg", path, function(ok)
        pendingThumbnails[id] = nil
        -- A later query can reference the same in-flight thumbnail. Only
        -- update its current row, never republish an older result list.
        local row = current.byId[id]
        if ok and row then
            row.icon = path
            launcher.setResults(current.query, current.rows)
        end
    end)
    if not started then pendingThumbnails[id] = nil end
end

local function fallback(request, title, action, glyph)
    launcher.setResults(request.query, { {
        id = "search:" .. request.text,
        title = noctalia.tr(title),
        subtitle = noctalia.tr(action),
        glyph = glyph or "alert-triangle",
    } })
end

local function showResults(request, entries)
    if type(entries) ~= "table" then
        fallback(request, "invalid", "retry")
        return
    end
    if next(entries) == nil then
        fallback(request, "empty", "tryAnother", "search-off")
        return
    end

    local directory = noctalia.pluginDir() .. "/cache/youtube"
    for _, video in ipairs(entries) do
        local id = type(video) == "table" and video.id
        if type(id) == "string" and id:match("^[A-Za-z0-9_-]+$") and not request.byId[id] then
            local title = type(video.title) == "string" and trim(video.title) or ""
            local row = {
                id = "video:" .. id,
                title = title ~= "" and title:gsub("%s+", " ") or noctalia.tr("untitled"),
                subtitle = subtitleFor(video),
                glyph = "brand-youtube",
            }
            request.byId[id] = row
            table.insert(request.rows, row)
            if #request.rows == MAX_RESULTS then break end
        end
    end
    if #request.rows == 0 then
        fallback(request, "invalid", "retry")
        return
    end
    local created
    for id, row in pairs(request.byId) do
        if not pendingThumbnails[id] then
            local path = directory .. "/" .. id .. ".mq.jpg"
            if noctalia.fileExists(path) then
                row.icon = path
            else
                if created == nil then created = noctalia.mkdirAll(directory) end
                if created then downloadThumbnail(id, path) end
            end
        end
    end
    launcher.setResults(request.query, request.rows)
end

local function browser()
    if noctalia.commandExists("xdg-open") then return "xdg-open" end
    if noctalia.commandExists("gio") then return "gio open" end
    return nil
end

function onQuery(query)
    local text = trim(query)
    local request = { query = query, text = text, rows = {}, byId = {} }
    current = request
    if text == "" then
        launcher.setResults(query, { {
            id = "hint",
            title = noctalia.tr("hint"),
            subtitle = noctalia.tr("example", { query = EXAMPLE }),
            glyph = "brand-youtube",
            query = EXAMPLE,
        } })
        return
    end
    if not browser() then
        fallback(request, "noBrowser", "copyLink", "package-off")
        return
    end
    if not noctalia.commandExists("yt-dlp") then
        fallback(request, "missing", "install", "package-off")
        return
    end

    local command = "yt-dlp --ignore-config --no-warnings --flat-playlist --dump-single-json"
        .. " --extractor-args youtubetab:approximate_date " .. shellQuote("ytsearch" .. MAX_RESULTS .. ":" .. text)
    local searching = true
    local started = noctalia.runAsync(command, function(result)
        if current ~= request then return end
        searching = false
        if result.timedOut or result.exitCode ~= 0 then
            fallback(request, result.timedOut and "timeout" or "failed", "retry")
            return
        end
        local payload = noctalia.json.decode(result.stdout or "")
        showResults(request, type(payload) == "table" and payload.entries)
    end, 15000)
    if not started then
        fallback(request, "failed", "retry")
        return
    end

    -- Launcher providers have no timer callback. Delay only the indicator,
    -- never the search itself, and clear the previous query's actions now.
    launcher.setResults(query, {})
    local function showLoading()
        if current == request and searching then
            launcher.setResults(query, { {
                id = "loading",
                title = noctalia.tr("loading"),
                glyph = "loader",
                query = query,
            } })
        end
    end
    if not noctalia.runAsync("sleep 0.15", showLoading) then showLoading() end
end

function onActivate(id)
    local videoId = id:match("^video:([A-Za-z0-9_-]+)$")
    local search = id:match("^search:(.+)$")
    local url
    if videoId then
        url = "https://www.youtube.com/watch?v=" .. videoId .. "&autoplay=1"
    elseif search then
        url = "https://www.youtube.com/results?search_query=" .. noctalia.string.urlEncode(search)
    else
        return
    end
    local opener = browser()
    if opener and noctalia.runAsync(opener .. " " .. shellQuote(url) .. " >/dev/null 2>&1") then return end
    if noctalia.copyToClipboard(url, "text/plain") then
        noctalia.notify("YouTube", noctalia.tr("copied"))
    else
        noctalia.notifyError("YouTube", noctalia.tr("noBrowser"))
    end
end
