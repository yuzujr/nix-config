local mp = require("mp")
local assdraw = require("mp.assdraw")
local utils = require("mp.utils")

local IMAGE_EXTENSIONS = {
    avif = true,
    bmp = true,
    gif = true,
    jpeg = true,
    jpg = true,
    png = true,
    webp = true,
}

local COLORS = {
    card_bg = "211816",      -- #161821
    card_border = "56423A",  -- #3A4256
    divider = "45322B",      -- #2B3245
    pill_bg = "382924",      -- #242938
    pill_border = "664E3F",  -- #3F4E66
    accent = "E8A772",       -- #72A7E8 (matches ModernZ theme)
    text_main = "F8F2EE",    -- #EEF2F8
    text_sub = "B8A59A",     -- #9AA5B8
    text_muted = "9B867C",   -- #7C869B
    status_ok = "7ECF8C",    -- #8CCF7E
    status_warn = "7BC0E5",  -- #E5C07B
}

local KEYBINDINGS = {
    { key = "Alt + h", desc = "打开播放历史菜单（右键点击顶部标题栏也可打开，同目录剧集自动去重）" },
    { key = "Alt + i", desc = "显示 / 隐藏当前本地影片的 NFO 元数据详情（评分、演职员、剧情简介）" },
    { key = "Alt + k", desc = "打开片头 / 片尾跳过管理菜单（设置、立即跳转、暂停 / 恢复、清除）" },
    { key = "Alt + [", desc = "将当前播放时间设为本目录片头结束点（下集起自动跳过）" },
    { key = "Alt + ]", desc = "将当前剩余时长设为本目录片尾开始点（到点自动切下一集）" },
    { key = "Alt + \\", desc = "清除本目录已保存的全部片头 / 片尾跳过设置" },
    { key = "Alt + /", desc = "显示 / 关闭本说明面板（也可按 Alt+? 或 F1）" },
}

local FEATURES = {
    { title = "同目录连播", desc = "自动将同目录相邻视频加入列表（< / > 切换上/下一集，忽略图片与纯音频）" },
    { title = "进度与历史", desc = "退出自动保存播放位置（下次续播），自动记录本地与在线播放历史" },
    { title = "界面与预览", desc = "ModernZ 控制栏 + Thumbfast 进度条缩略图预览 + MPRIS 桌面媒体联动" },
    { title = "字幕与流媒", desc = "自动模糊匹配外挂中文字幕（zh-CN / zh-Hans）；yt-dlp 在线流最高 2160p" },
}

local overlay = mp.create_osd_overlay("ass-events")
overlay.res_x = 1280
overlay.res_y = 720

local visible = false

local function trim(value)
    return (value:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function strip_extension(name)
    return (name:gsub("%.[^./]+$", ""))
end

local function normalized_stem(name)
    name = strip_extension(name)
    name = name:gsub("[%s%._%-]+[Cc][Dd]%s*%d+", " ")
    name = name:gsub("[%s%._%-]+", " ")
    return trim(name):lower()
end

local function file_exists(path)
    local info = utils.file_info(path)
    return info and info.is_file
end

local function has_nfo(video_path)
    local directory, filename = utils.split_path(video_path)
    local stem = strip_extension(filename)
    if file_exists(utils.join_path(directory, stem .. ".nfo")) then
        return true
    end
    if file_exists(utils.join_path(directory, "movie.nfo")) then
        return true
    end
    local files = utils.readdir(directory, "files") or {}
    local count = 0
    local wanted = normalized_stem(filename)
    for _, name in ipairs(files) do
        if name:lower():match("%.nfo$") then
            count = count + 1
            if normalized_stem(name) == wanted then
                return true
            end
        end
    end
    return count == 1
end

local function format_time(seconds)
    local total = math.max(0, math.floor((seconds or 0) + 0.5))
    local hours = math.floor(total / 3600)
    local minutes = math.floor((total % 3600) / 60)
    local secs = total % 60
    if hours > 0 then
        return string.format("%d:%02d:%02d", hours, minutes, secs)
    end
    return string.format("%02d:%02d", minutes, secs)
end

local function get_state_dir()
    local state_dir = mp.command_native({ "expand-path", "~~state/" })
    if state_dir and state_dir ~= "" then
        return state_dir:gsub("/+$", "")
    end
    local xdg_state = os.getenv("XDG_STATE_HOME")
    if xdg_state and xdg_state ~= "" then
        return utils.join_path(xdg_state:gsub("/+$", ""), "mpv")
    end
    local home = os.getenv("HOME")
    if home and home ~= "" then
        return utils.join_path(home:gsub("/+$", ""), ".local/state/mpv")
    end
    return "/tmp/mpv-state"
end

local function read_skip_entry(directory)
    local state_file = utils.join_path(get_state_dir(), "skip-intro.json")
    local file = io.open(state_file, "rb")
    if not file then
        return nil
    end
    local content = file:read("*a")
    file:close()
    if not content or content == "" then
        return nil
    end
    local data = utils.parse_json(content)
    if type(data) ~= "table" or type(data[directory]) ~= "table" then
        return nil
    end
    return data[directory]
end

local function build_live_status()
    local path = mp.get_property("path")
    if not path or path == "" then
        return string.format("{\\1c&H%s&}当前状态：空载待机", COLORS.text_muted)
    end
    if path:match("^%a[%w+.-]*://") then
        return string.format("{\\1c&H%s&}当前状态：在线流媒体", COLORS.accent)
    end

    local ext = path:lower():match("%.([^./]+)$")
    if ext and IMAGE_EXTENSIONS[ext] then
        return string.format("{\\1c&H%s&}当前状态：静态图片", COLORS.text_muted)
    end

    if path:sub(1, 1) ~= "/" then
        local workdir = mp.get_property("working-directory", "")
        if workdir ~= "" then
            path = utils.join_path(workdir, path)
        end
    end

    local nfo_part
    if has_nfo(path) then
        nfo_part = string.format("{\\1c&H%s&}NFO 已匹配", COLORS.status_ok)
    else
        nfo_part = string.format("{\\1c&H%s&}无 NFO", COLORS.text_muted)
    end

    local dir = utils.split_path(path)
    if dir and dir ~= "/" then
        dir = dir:gsub("/+$", "")
    end

    local skip_part
    local entry = dir and read_skip_entry(dir) or nil
    local intro = entry and tonumber(entry.intro) or nil
    local outro = entry and tonumber(entry.outro_remaining) or nil
    if (intro and intro > 0) or (outro and outro > 0) then
        local chunks = {}
        if intro and intro > 0 then
            chunks[#chunks + 1] = "片头 " .. format_time(intro)
        end
        if outro and outro > 0 then
            chunks[#chunks + 1] = "片尾 -" .. format_time(outro)
        end
        if entry.enabled == false then
            skip_part = string.format("{\\1c&H%s&}%s（已暂停）", COLORS.status_warn, table.concat(chunks, " / "))
        else
            skip_part = string.format("{\\1c&H%s&}%s", COLORS.status_ok, table.concat(chunks, " / "))
        end
    else
        skip_part = string.format("{\\1c&H%s&}未设跳过", COLORS.text_muted)
    end

    local sep = string.format("{\\1c&H%s&}  ·  ", COLORS.text_muted)
    return nfo_part .. sep .. skip_part
end

local function draw_rect(ass, x0, y0, x1, y1, r, fill_bgr, fill_alpha, border_bgr, border_size)
    ass:new_event()
    ass:an(7)
    ass:pos(0, 0)
    local style = string.format("{\\1c&H%s&\\1a&H%s&", fill_bgr, fill_alpha)
    if border_size and border_size > 0 and border_bgr then
        style = style .. string.format("\\bord%.1f\\3c&H%s&\\3a&H%s&", border_size, border_bgr, fill_alpha)
    else
        style = style .. "\\bord0"
    end
    style = style .. "\\shad0}"
    ass:append(style)
    ass:draw_start()
    ass:round_rect_cw(x0, y0, x1, y1, r)
    ass:draw_stop()
end

local function draw_text(ass, x, y, align, style, text)
    ass:new_event()
    ass:an(align)
    ass:pos(x, y)
    ass:append("{\\bord0\\shad0" .. style .. "}" .. text)
end

local function render()
    local ass = assdraw.ass_new()

    local card_x0, card_y0 = 190, 68
    local card_x1, card_y1 = 1090, 656
    local inner_left = 226
    local inner_right = 1054

    -- Main card and horizontal dividers
    draw_rect(ass, card_x0, card_y0, card_x1, card_y1, 14, COLORS.card_bg, "18", COLORS.card_border, 1.5)
    draw_rect(ass, inner_left, 132, inner_right, 133, 0, COLORS.divider, "00")
    draw_rect(ass, inner_left, 430, inner_right, 431, 0, COLORS.divider, "00")
    draw_rect(ass, inner_left, 612, inner_right, 613, 0, COLORS.divider, "00")

    -- Keycap pills (drawn before text so labels render cleanly on top)
    local key_start_y = 180
    local key_row_h = 34
    local pill_w = 114
    local pill_h = 24
    for i = 1, #KEYBINDINGS do
        local y = key_start_y + (i - 1) * key_row_h
        draw_rect(
            ass,
            inner_left,
            y,
            inner_left + pill_w,
            y + pill_h,
            6,
            COLORS.pill_bg,
            "10",
            COLORS.pill_border,
            1.0
        )
    end

    -- Header
    draw_text(
        ass,
        inner_left,
        100,
        4,
        string.format("\\fs24\\b1\\1c&H%s&", COLORS.text_main),
        "mpv 自定义功能说明"
    )
    draw_text(ass, inner_right, 100, 6, "\\fs15", build_live_status())

    -- Section 1: Keybindings
    draw_text(
        ass,
        inner_left,
        156,
        4,
        string.format("\\fs16\\b1\\1c&H%s&", COLORS.accent),
        "自定义键位与鼠标交互"
    )

    local desc_x = inner_left + pill_w + 20
    for i, item in ipairs(KEYBINDINGS) do
        local center_y = key_start_y + (i - 1) * key_row_h + pill_h / 2
        draw_text(
            ass,
            inner_left + pill_w / 2,
            center_y,
            5,
            string.format("\\fnMaple Mono NF CN\\fs15\\b1\\1c&H%s&", COLORS.accent),
            item.key
        )
        draw_text(
            ass,
            desc_x,
            center_y,
            4,
            string.format("\\fs16\\1c&H%s&", COLORS.text_main),
            item.desc
        )
    end

    -- Section 2: Active custom features
    draw_text(
        ass,
        inner_left,
        454,
        4,
        string.format("\\fs16\\b1\\1c&H%s&", COLORS.accent),
        "已启用的自动化与增强特性"
    )

    local feat_start_y = 488
    local feat_row_h = 30
    for i, feat in ipairs(FEATURES) do
        local y = feat_start_y + (i - 1) * feat_row_h
        draw_text(
            ass,
            inner_left,
            y,
            4,
            string.format("\\fs16\\b1\\1c&H%s&", COLORS.text_main),
            feat.title
        )
        draw_text(
            ass,
            desc_x,
            y,
            4,
            string.format("\\fs15\\1c&H%s&", COLORS.text_sub),
            feat.desc
        )
    end

    -- Footer
    draw_text(
        ass,
        640,
        634,
        5,
        string.format("\\fs14\\1c&H%s&", COLORS.text_muted),
        "按 Esc / Alt+/ / F1 关闭面板   ·   按 ? 查看 mpv 原生全部键位"
    )

    overlay.data = ass.text
    overlay:update()
end

local function hide_help()
    if not visible then
        return
    end
    visible = false
    mp.remove_key_binding("close-help")
    overlay:remove()
end

local function show_help()
    visible = true
    render()
    mp.add_forced_key_binding("ESC", "close-help", hide_help)
end

local function toggle_help()
    if visible then
        hide_help()
    else
        show_help()
    end
end

local function refresh_if_visible()
    if visible then
        render()
    end
end

mp.register_event("file-loaded", refresh_if_visible)
mp.register_event("end-file", refresh_if_visible)

mp.add_key_binding("Alt+/", "toggle", toggle_help)
mp.add_key_binding("Alt+?", "toggle-shift", toggle_help)
mp.add_key_binding("F1", "toggle-f1", toggle_help)

mp.register_script_message("toggle", toggle_help)
mp.register_script_message("show", show_help)
mp.register_script_message("hide", hide_help)
