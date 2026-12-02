local mp = require("mp")
local utils = require("mp.utils")
local input = require("mp.input")

local MAX_ENTRIES = 50
local TAIL_BYTES = 262144

local IMAGE_EXTENSIONS = {
    avif = true,
    bmp = true,
    gif = true,
    jpeg = true,
    jpg = true,
    png = true,
    webp = true,
}

local menu_open = false

local function format_entry_label(entry, dir, filename, is_remote)
    local title_part
    if is_remote then
        title_part = (entry.title and entry.title ~= "") and entry.title or entry.path
    else
        local _, parent = utils.split_path(dir)
        if parent and parent ~= "" and parent ~= "." and not filename:find(parent, 1, true) then
            title_part = parent .. " / " .. filename
        else
            title_part = filename
        end
    end

    local ts = tonumber(entry.time)
    if ts and ts > 0 then
        return os.date("%m-%d %H:%M", ts) .. "  ·  " .. title_part
    end
    return title_part
end

local function load_deduped_history()
    local raw_path = mp.get_property("watch-history-path")
    if not raw_path or raw_path == "" then
        return {}, {}
    end
    local history_path = mp.command_native({ "expand-path", raw_path })
    local file = io.open(history_path, "rb")
    if not file then
        return {}, {}
    end

    local size = file:seek("end") or 0
    if size > TAIL_BYTES then
        file:seek("set", size - TAIL_BYTES)
        file:read("*l")
    else
        file:seek("set", 0)
    end

    local lines = {}
    for line in file:lines() do
        if line ~= "" then
            lines[#lines + 1] = line
        end
    end
    file:close()

    local labels = {}
    local paths = {}
    local seen_paths = {}
    local seen_dirs = {}
    local current_path = mp.get_property("path")

    for i = #lines, 1, -1 do
        local entry = utils.parse_json(lines[i])
        if type(entry) == "table" and type(entry.path) == "string" and entry.path ~= "" then
            local path = entry.path
            if not seen_paths[path] then
                seen_paths[path] = true
                local is_remote = path:match("^%a[%w+.-]*://") ~= nil
                if is_remote then
                    labels[#labels + 1] = format_entry_label(entry, nil, nil, true)
                    paths[#paths + 1] = path
                else
                    local ext = path:lower():match("%.([^./]+)$")
                    if not (ext and IMAGE_EXTENSIONS[ext]) then
                        local info = utils.file_info(path)
                        if info and info.is_file then
                            local dir, filename = utils.split_path(path)
                            if dir and dir ~= "/" then
                                dir = dir:gsub("/+$", "")
                            end
                            if dir and not seen_dirs[dir] then
                                seen_dirs[dir] = true
                                local mark = (current_path == path) and "  [当前]" or ""
                                labels[#labels + 1] = format_entry_label(entry, dir, filename, false) .. mark
                                paths[#paths + 1] = path
                            end
                        end
                    end
                end
                if #paths >= MAX_ENTRIES then
                    break
                end
            end
        end
    end

    return labels, paths
end

local function open_history(event)
    if type(event) == "table" and (event.event == "up" or event.event == "repeat") then
        return
    end
    if menu_open then
        input.terminate()
        return
    end

    local labels, paths = load_deduped_history()
    if #paths == 0 then
        mp.osd_message("暂无播放历史记录", 2.5)
        return
    end

    menu_open = true
    input.select({
        prompt = "播放历史：",
        items = labels,
        submit = function(index)
            if index and paths[index] then
                mp.commandv("loadfile", paths[index], "replace")
            end
        end,
        closed = function()
            menu_open = false
        end,
    })
end

mp.add_key_binding("Alt+h", "history", open_history, { complex = true })
mp.register_script_message("open", function()
    open_history()
end)
