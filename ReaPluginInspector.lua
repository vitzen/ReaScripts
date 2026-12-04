-- @description Анализ плагинов по трекам (с разделением JS и основных), поиск ссылок ReaPack (index.xml) и экспорт в TXT (UTF-8 BOM)
-- @version 5.6
-- @author AI Assistant

---@diagnostic disable: undefined-global
local r = reaper

--------------------------------------------------------------------------------
-- 1. ВСПОМОГАТЕЛЬНЫЕ ФУНКЦИИ ДЛЯ UTF-8 И ФОРМАТИРОВАНИЯ ТАБЛИЦЫ
--------------------------------------------------------------------------------

local function utf8_len(s)
  if not s then return 0 end
  local _, count = s:gsub("[^\128-\191]", "")
  return count
end

local function utf8_sub(s, max_chars)
  if utf8_len(s) <= max_chars then return s end
  local res = {}
  local count = 0
  for char in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
    count = count + 1
    if count > max_chars then break end
    table.insert(res, char)
  end
  return table.concat(res)
end

local function wrap_text(text, width)
  local lines = {}
  if not text or text == "" then return {""} end
  for raw_line in (text .. "\n"):gmatch("(.-)\n") do
    if raw_line == "" then
      table.insert(lines, "")
    else
      local current = ""
      for char in raw_line:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        if utf8_len(current) >= width then
          table.insert(lines, current)
          current = char
        else
          current = current .. char
        end
      end
      if current ~= "" then
        table.insert(lines, current)
      end
    end
  end
  return lines
end

local function pad_right(s, width)
  local len = utf8_len(s)
  if len >= width then return utf8_sub(s, width) end
  return s .. string.rep(" ", width - len)
end

local function pad_center(s, width)
  local len = utf8_len(s)
  if len >= width then return utf8_sub(s, width) end
  local left = math.floor((width - len) / 2)
  local right = width - len - left
  return string.rep(" ", left) .. s .. string.rep(" ", right)
end

local function decode_xml_entities(str)
  if not str then return "" end
  return str:gsub("&apos;", "'")
            :gsub("&quot;", '"')
            :gsub("&amp;", "&")
            :gsub("&lt;", "<")
            :gsub("&gt;", ">")
end

--------------------------------------------------------------------------------
-- 2. ПОИСК И ПАРСИНГ REAPACK (reapack.ini + XML-ИНДЕКСЫ)
--------------------------------------------------------------------------------

local reapack_cache = nil
local global_repos_list = {}

local function url_decode(str)
  if not str then return "" end
  return str:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)
end

local function normalize_github_index_url(url)
  if not url then return nil end
  local user, repo = url:match("https?://github%.com/([^/]+)/([^/]+)/raw/([^/]+)/")
  if user and repo then
    return string.format("https://raw.githubusercontent.com/%s/%s/master/index.xml", user, repo)
  end
  local r_user, r_repo = url:match("https?://raw%.githubusercontent%.com/([^/]+)/([^/]+)/")
  if r_user and r_repo then
    return string.format("https://raw.githubusercontent.com/%s/%s/master/index.xml", r_user, r_repo)
  end
  return nil
end

local function build_reapack_cache()
  reapack_cache = {
    by_path = {},
    by_filename = {},
    by_folder = {}
  }
  global_repos_list = {}

  local res_path = r.GetResourcePath()
  local sep = package.config:sub(1, 1)
  local reapack_dir = res_path .. sep .. "ReaPack"

  local remote_urls = {}
  local ini_file = io.open(res_path .. sep .. "reapack.ini", "r")
  if ini_file then
    for line in ini_file:lines() do
      local name, url = line:match("^remote%d+=([^|]+)|(https?://[^|%s]+)")
      if name and url then
        remote_urls[name] = url
        remote_urls[name:lower()] = url
      end
    end
    ini_file:close()
  end

  local seen_repos = {}

  local function scan_xml_dir(dir_path)
    local i = 0
    while true do
      local file = r.EnumerateFiles(dir_path, i)
      if not file then break end
      if file:match("%.xml$") then
        local f = io.open(dir_path .. sep .. file, "r")
        if f then
          local content = f:read("*a")
          f:close()

          local xml_repo_name = content:match('<index[^>]+name="([^"]+)"') or file:gsub("%.xml$", "")
          xml_repo_name = decode_xml_entities(xml_repo_name)
          local file_base_name = decode_xml_entities(file:gsub("%.xml$", ""))

          local direct_index = remote_urls[xml_repo_name]
                            or remote_urls[xml_repo_name:lower()]
                            or remote_urls[file_base_name]
                            or remote_urls[file_base_name:lower()]

          local first_source_url = content:match("<source[^>]*>(https?://[^<]+)</source>")
          local fallback_index = normalize_github_index_url(first_source_url)
          local final_url = direct_index or fallback_index

          if final_url then
            if not seen_repos[xml_repo_name] then
              seen_repos[xml_repo_name] = true
              table.insert(global_repos_list, { name = xml_repo_name, url = final_url })
            end

            local repo_info = {
              repo_name = xml_repo_name,
              best_url = final_url
            }

            reapack_cache.by_folder[xml_repo_name:lower()] = repo_info
            reapack_cache.by_folder[file_base_name:lower()] = repo_info

            for src_url in content:gmatch("<source[^>]*>(https?://[^<]+)</source>") do
              local decoded_url = url_decode(src_url):gsub("\\", "/"):lower()
              local rel_path = decoded_url:match("https?://[^/]+/[^/]+/[^/]+/[^/]+/[^/]+/(.+)$")
              if rel_path then
                reapack_cache.by_path[rel_path] = repo_info
              end
              local fname = decoded_url:match("([^/]+)$")
              if fname and fname ~= "" then
                reapack_cache.by_filename[fname] = repo_info
              end
            end
          end
        end
      end
      i = i + 1
    end
  end

  scan_xml_dir(reapack_dir)
  scan_xml_dir(reapack_dir .. sep .. "cache")

  table.sort(global_repos_list, function(a, b) return a.name:lower() < b.name:lower() end)
end

local function extract_url_from_file(filepath)
  local f = io.open(filepath, "r")
  if not f then return nil end
  local lines_read = 0
  local found_url = nil
  for line in f:lines() do
    lines_read = lines_read + 1
    if lines_read > 60 then break end
    local url = line:match("(https?://[%w%.%-_~:/?#%[%]@!$&'()*+,;=]+)")
    if url then
      found_url = url
      break
    end
  end
  f:close()
  return found_url
end

local function find_repo_for_ident(fx_ident, is_script)
  if not reapack_cache then build_reapack_cache() end
  if not fx_ident or fx_ident == "" then return nil end

  local clean_ident = fx_ident:gsub("\\", "/")
  local lower_ident = clean_ident:lower()

  for cached_path, info in pairs(reapack_cache.by_path) do
    if cached_path == lower_ident or lower_ident:find(cached_path, 1, true) or cached_path:find(lower_ident, 1, true) then
      return info
    end
  end

  local top_folder = lower_ident:match("^([^/]+)/")
  if top_folder and reapack_cache.by_folder[top_folder] then
    return reapack_cache.by_folder[top_folder]
  end

  local fname = lower_ident:match("([^/]+)$")
  if fname then
    if reapack_cache.by_filename[fname] then
      return reapack_cache.by_filename[fname]
    end
    if not fname:match("%.jsfx$") and reapack_cache.by_filename[fname .. ".jsfx"] then
      return reapack_cache.by_filename[fname .. ".jsfx"]
    end
  end

  local res_path = r.GetResourcePath()
  local sep = package.config:sub(1, 1)
  local sub_dir = is_script and "Scripts" or "Effects"
  local full_path = res_path .. sep .. sub_dir .. sep .. clean_ident:gsub("/", sep)
  local url = extract_url_from_file(full_path) or extract_url_from_file(full_path .. ".jsfx")
  if url then
    return { repo_name = "Указано в файле", best_url = url }
  end

  return nil
end

--------------------------------------------------------------------------------
-- 3. СКАНИРОВАНИЕ ПРОЕКТА И ФОРМИРОВАНИЕ ОТЧЕТА
--------------------------------------------------------------------------------

local function run_scanner(only_js)
  r.ClearConsole()
  local report_lines = {}

  local function add_line(str)
    table.insert(report_lines, tostring(str or ""))
  end

  local _, proj_full_path = r.EnumProjects(-1, "")
  local sep = package.config:sub(1, 1)
  local is_saved = (proj_full_path and proj_full_path ~= "")

  local proj_dir = r.GetResourcePath()
  local proj_filename = "Unsaved_Project"

  if is_saved then
    proj_dir = proj_full_path:match("^(.*)[\\/][^\\/]+$") or proj_dir
    proj_filename = proj_full_path:match("([^\\/]+)$") or proj_filename
  end

  local mode_label = only_js and "ТОЛЬКО JS-ПЛАГИНЫ (JSFX)" or "ВСЕ ПЛАГИНЫ ПРОЕКТА"

  add_line("ПРОЕКТ: " .. proj_filename .. "  |  РЕЖИМ: " .. mode_label .. "  |  ДАТА: " .. os.date("%Y-%m-%d %H:%M"))

  local standard_plugins = {}
  local js_plugins = {}

  local function register_fx(fx_name, location, fx_ident)
    if not fx_name or fx_name == "" then return end
    local is_js = (fx_name:match("^JS:") ~= nil)
    if only_js and not is_js then return end

    local target_table = is_js and js_plugins or standard_plugins

    if not target_table[fx_name] then
      local display_plugin_name = fx_name
      if is_js and fx_ident and fx_ident ~= "" then
        display_plugin_name = fx_name .. " [" .. fx_ident:gsub("\\", "/") .. "]"
      end

      target_table[fx_name] = {
        display_name = display_plugin_name,
        total = 0,
        locations = {},
        location_order = {},
        is_js = is_js,
        repo_info = is_js and find_repo_for_ident(fx_ident, false) or nil
      }
    end

    local p = target_table[fx_name]
    p.total = p.total + 1
    if not p.locations[location] then
      p.locations[location] = 0
      table.insert(p.location_order, location)
    end
    p.locations[location] = p.locations[location] + 1
  end

  -- 1. Master Track FX
  local master = r.GetMasterTrack(0)
  for i = 0, r.TrackFX_GetCount(master) - 1 do
    local _, fx_name = r.TrackFX_GetFXName(master, i, "")
    local _, fx_ident = r.TrackFX_GetNamedConfigParm(master, i, "fx_ident")
    register_fx(fx_name, "Master Track", fx_ident)
  end

  -- 2. Monitoring FX
  for i = 0, r.TrackFX_GetRecCount(master) - 1 do
    local idx = 0x1000000 + i
    local _, fx_name = r.TrackFX_GetFXName(master, idx, "")
    local _, fx_ident = r.TrackFX_GetNamedConfigParm(master, idx, "fx_ident")
    register_fx(fx_name, "Monitoring FX", fx_ident)
  end

  -- 3. Все треки (Track FX и Input FX)
  for t = 0, r.CountTracks(0) - 1 do
    local track = r.GetTrack(0, t)
    local _, track_name = r.GetTrackName(track)
    local track_label = string.format("Трек %d (%s)", t + 1, track_name)

    for f = 0, r.TrackFX_GetCount(track) - 1 do
      local _, fx_name = r.TrackFX_GetFXName(track, f, "")
      local _, fx_ident = r.TrackFX_GetNamedConfigParm(track, f, "fx_ident")
      register_fx(fx_name, track_label, fx_ident)
    end

    for f = 0, r.TrackFX_GetRecCount(track) - 1 do
      local idx = 0x1000000 + f
      local _, fx_name = r.TrackFX_GetFXName(track, idx, "")
      local _, fx_ident = r.TrackFX_GetNamedConfigParm(track, idx, "fx_ident")
      register_fx(fx_name, track_label .. " [Input FX]", fx_ident)
    end
  end

  -- 4. Take FX
  for i = 0, r.CountMediaItems(0) - 1 do
    local item = r.GetMediaItem(0, i)
    local track = r.GetMediaItem_Track(item)
    local _, track_name = r.GetTrackName(track)
    for tk = 0, r.CountTakes(item) - 1 do
      local take = r.GetTake(item, tk)
      if take then
        for f = 0, r.TakeFX_GetCount(take) - 1 do
          local _, fx_name = r.TakeFX_GetFXName(take, f, "")
          local _, fx_ident = r.TakeFX_GetNamedConfigParm(take, f, "fx_ident")
          register_fx(fx_name, string.format("Take FX (Трек '%s')", track_name), fx_ident)
        end
      end
    end
  end

  local used_repos = {}

  -- Функция отрисовки отдельной таблицы для группы плагинов
  local function render_plugin_section(section_title, plugin_dict, show_repo_col)
    local sorted_names = {}
    for name in pairs(plugin_dict) do
      table.insert(sorted_names, name)
    end
    table.sort(sorted_names)

    add_line("\n====================================================================================================================================")
    add_line(string.format("%s (Уникальных: %d)", section_title, #sorted_names))
    add_line("====================================================================================================================================")

    if show_repo_col then
      local col1_w, col2_w, col3_w, col4_w = 40, 7, 38, 46
      local sep_line = string.format("+%s+%s+%s+%s+",
        string.rep("-", col1_w + 2),
        string.rep("-", col2_w + 2),
        string.rep("-", col3_w + 2),
        string.rep("-", col4_w + 2)
      )

      add_line(sep_line)
      add_line(string.format("| %s | %s | %s | %s |",
        pad_right("JS-плагин", col1_w),
        pad_center("Шт.", col2_w),
        pad_right("Где используется", col3_w),
        pad_right("Репозиторий / Источник", col4_w)
      ))
      add_line(sep_line)

      if #sorted_names == 0 then
        add_line(string.format("| %s | %s | %s | %s |",
          pad_right("JS-плагины не найдены.", col1_w),
          pad_center("-", col2_w),
          pad_right("-", col3_w),
          pad_right("-", col4_w)
        ))
        add_line(sep_line)
        return
      end

      for _, name in ipairs(sorted_names) do
        local p = plugin_dict[name]
        local loc_lines = {}
        for _, loc in ipairs(p.location_order) do
          local cnt = p.locations[loc]
          if cnt > 1 then
            table.insert(loc_lines, string.format("%s (%d шт.)", loc, cnt))
          else
            table.insert(loc_lines, loc)
          end
        end

        local repo_text = "Стандартный (Cockos) / локальный"
        if p.repo_info then
          repo_text = p.repo_info.repo_name .. "\n" .. p.repo_info.best_url
          used_repos[p.repo_info.best_url] = p.repo_info.repo_name
        end

        local c1_lines = wrap_text(p.display_name, col1_w)
        local c2_lines = { tostring(p.total) }
        local c3_lines = wrap_text(table.concat(loc_lines, "\n"), col3_w)
        local c4_lines = wrap_text(repo_text, col4_w)

        local max_rows = math.max(#c1_lines, #c2_lines, #c3_lines, #c4_lines)
        for row = 1, max_rows do
          add_line(string.format("| %s | %s | %s | %s |",
            pad_right(c1_lines[row] or "", col1_w),
            pad_center(c2_lines[row] or "", col2_w),
            pad_right(c3_lines[row] or "", col3_w),
            pad_right(c4_lines[row] or "", col4_w)
          ))
        end
        add_line(sep_line)
      end
    else
      -- Таблица для основных плагинов (VST, VST3, AU, CLAP) без колонки ReaPack
      local col1_w, col2_w, col3_w = 56, 7, 68
      local sep_line = string.format("+%s+%s+%s+",
        string.rep("-", col1_w + 2),
        string.rep("-", col2_w + 2),
        string.rep("-", col3_w + 2)
      )

      add_line(sep_line)
      add_line(string.format("| %s | %s | %s |",
        pad_right("Плагин (VST / VST3 / AU / CLAP)", col1_w),
        pad_center("Шт.", col2_w),
        pad_right("Где используется", col3_w)
      ))
      add_line(sep_line)

      if #sorted_names == 0 then
        add_line(string.format("| %s | %s | %s |",
          pad_right("Основные плагины не найдены.", col1_w),
          pad_center("-", col2_w),
          pad_right("-", col3_w)
        ))
        add_line(sep_line)
        return
      end

      for _, name in ipairs(sorted_names) do
        local p = plugin_dict[name]
        local loc_lines = {}
        for _, loc in ipairs(p.location_order) do
          local cnt = p.locations[loc]
          if cnt > 1 then
            table.insert(loc_lines, string.format("%s (%d шт.)", loc, cnt))
          else
            table.insert(loc_lines, loc)
          end
        end

        local c1_lines = wrap_text(p.display_name, col1_w)
        local c2_lines = { tostring(p.total) }
        local c3_lines = wrap_text(table.concat(loc_lines, "\n"), col3_w)

        local max_rows = math.max(#c1_lines, #c2_lines, #c3_lines)
        for row = 1, max_rows do
          add_line(string.format("| %s | %s | %s |",
            pad_right(c1_lines[row] or "", col1_w),
            pad_center(c2_lines[row] or "", col2_w),
            pad_right(c3_lines[row] or "", col3_w)
          ))
        end
        add_line(sep_line)
      end
    end
  end

  -- Выводим секции в зависимости от выбранного режима
  if not only_js then
    render_plugin_section("1. ОСНОВНЫЕ ПЛАГИНЫ (VST, VST3, AU, CLAP И ДР.)", standard_plugins, false)
    render_plugin_section("2. JS-ПЛАГИНЫ (JSFX) И РЕПОЗИТОРИИ", js_plugins, true)
  else
    render_plugin_section("JS-ПЛАГИНЫ (JSFX) И РЕПОЗИТОРИИ", js_plugins, true)
  end

  -- 5. Action Markers (только в режиме All plugins)
  if not only_js then
    add_line("\n====================================================================================================================================")
    add_line("3. ACTION-МАРКЕРЫ (СКРИПТЫ И ЭКШЕНЫ В ТАЙМЛАЙНЕ)")
    add_line("====================================================================================================================================")
    local _, num_markers, num_regions = r.CountProjectMarkers(0)
    local action_markers_found = 0

    for i = 0, (num_markers + num_regions) - 1 do
      local _, isrgn, pos, _, name, idx = r.EnumProjectMarkers(i)
      if not isrgn and name:sub(1, 1) == "!" then
        action_markers_found = action_markers_found + 1
        local action_id = name:sub(2)
        local cmd_id = r.NamedCommandLookup(action_id)
        local desc = "Неизвестный экшен/скрипт"
        local script_info = nil

        if cmd_id ~= 0 then
          local text = r.kbd_getTextFromCmd(cmd_id, 0)
          if text and text ~= "" then
            desc = text
            local script_rel = text:match("^Script:%s*(.+)$")
            if script_rel then
              script_info = find_repo_for_ident(script_rel, true)
              if script_info then
                used_repos[script_info.best_url] = script_info.repo_name
              end
            end
          end
        end

        local repo_suffix = ""
        if script_info then
          repo_suffix = string.format(" | Репозиторий (%s): %s", script_info.repo_name, script_info.best_url)
        end
        add_line(string.format("• Маркер #%d (%.2f сек): %s -> [%s]%s", idx, pos, name, desc, repo_suffix))
      end
    end
    if action_markers_found == 0 then
      add_line("• Action-маркеры не найдены.")
    end
  end

  -- 6. Ссылки ReaPack для текущего проекта
  add_line("\n====================================================================================================================================")
  add_line("ССЫЛКИ ДЛЯ ИМПОРТА В REAPACK (Extensions -> ReaPack -> Import repositories)")
  add_line("====================================================================================================================================")
  local repo_count = 0
  for url, r_name in pairs(used_repos) do
    add_line(string.format("• [%s] %s", r_name, url))
    repo_count = repo_count + 1
  end
  if repo_count == 0 then
    add_line("• Сторонние репозитории ReaPack в данном проекте не обнаружены.")
  end

  -- 7. Справочный список всех глобальных репозиториев в системе
  add_line("\n====================================================================================================================================")
  add_line("СПРАВОЧНО: ВСЕ РЕПОЗИТОРИИ REAPACK, УСТАНОВЛЕННЫЕ В ВАШЕМ REAPER (ГЛОБАЛЬНО)")
  add_line("ВНИМАНИЕ: Это общий список всех репозиториев, подключенных в вашей системе.")
  add_line("Они НЕ обязательно используются в текущем проекте (для переноса проекта используйте блок выше).")
  add_line("====================================================================================================================================")
  if #global_repos_list == 0 then
    add_line("• В системе не найдены установленные репозитории ReaPack.")
  else
    for _, item in ipairs(global_repos_list) do
      add_line(string.format("• %-35s -> %s", item.name, item.url))
    end
  end

  -- 8. Сохранение отчета в папку проекта с префиксом "_"
  local report_filename = only_js and "_JS_Plugins_and_Repos_Report.txt" or "_All_Plugins_Report.txt"
  local report_filepath = proj_dir .. sep .. report_filename

  local out_file, err = io.open(report_filepath, "wb")
  if out_file then
    local utf8_bom = "\239\187\191"
    out_file:write(utf8_bom .. table.concat(report_lines, "\n"))
    out_file:close()

    local success_title = only_js
      and "Отчет по JS-плагинам и репозиториям ReaPack сохранен в папку проекта:"
      or "Отчет по всем плагинам проекта сохранен в папку проекта:"

    r.ShowConsoleMsg(success_title .. "\n" .. report_filepath .. "\n")
  else
    r.ShowConsoleMsg("[ОШИБКА] Не удалось сохранить файл отчета: " .. tostring(err) .. "\n")
  end
end

--------------------------------------------------------------------------------
-- 4. ГРАФИЧЕСКОЕ ОКНО ВЫБОРА С ЧЕКБОКСАМИ (GFX)
--------------------------------------------------------------------------------

local selected_option = 1

local function draw_checkbox(x, y, size, checked)
  gfx.set(0.65, 0.65, 0.65, 1)
  gfx.rect(x, y, size, size, false)
  if checked then
    gfx.set(0.25, 0.80, 0.45, 1)
    gfx.rect(x + 3, y + 3, size - 6, size - 6, true)
  end
end

local function point_in_rect(px, py, rx, ry, rw, rh)
  return px >= rx and px <= (rx + rw) and py >= ry and py <= (ry + rh)
end

local last_mouse_cap = 0

local function gui_loop()
  local char = gfx.getchar()
  if char < 0 or char == 27 then
    gfx.quit()
    return
  end

  if char == 49 then
    selected_option = 1
  elseif char == 50 then
    selected_option = 2
  elseif char == 13 then
    gfx.quit()
    run_scanner(selected_option == 2)
    return
  end

  gfx.set(0.16, 0.16, 0.18, 1)
  gfx.rect(0, 0, gfx.w, gfx.h, true)

  gfx.setfont(1, "Arial", 16, string.byte("b"))
  gfx.set(0.95, 0.95, 0.95, 1)
  gfx.x, gfx.y = 20, 18
  gfx.drawstr("Выберите режим сканирования плагинов:")

  local opt1_x, opt1_y, opt1_w, opt1_h = 20, 55, 380, 32
  draw_checkbox(opt1_x, opt1_y + 6, 18, selected_option == 1)
  gfx.setfont(2, "Arial", 15, 0)
  gfx.set(0.90, 0.90, 0.90, 1)
  gfx.x, gfx.y = opt1_x + 28, opt1_y + 6
  gfx.drawstr("All plugins (Все плагины: VST, VST3, AU, CLAP, JS)")

  local opt2_x, opt2_y, opt2_w, opt2_h = 20, 95, 380, 32
  draw_checkbox(opt2_x, opt2_y + 6, 18, selected_option == 2)
  gfx.x, gfx.y = opt2_x + 28, opt2_y + 6
  gfx.drawstr("Only JS plugins (Только JS-плагины и репозитории)")

  local btn_x, btn_y, btn_w, btn_h = 20, 145, 140, 32
  local hover_btn = point_in_rect(gfx.mouse_x, gfx.mouse_y, btn_x, btn_y, btn_w, btn_h)
  if hover_btn then
    gfx.set(0.28, 0.56, 0.85, 1)
  else
    gfx.set(0.22, 0.48, 0.76, 1)
  end
  gfx.rect(btn_x, btn_y, btn_w, btn_h, true)
  gfx.setfont(1, "Arial", 15, string.byte("b"))
  gfx.set(1, 1, 1, 1)
  local str_w, str_h = gfx.measurestr("Запустить")
  gfx.x = btn_x + (btn_w - str_w) / 2
  gfx.y = btn_y + (btn_h - str_h) / 2
  gfx.drawstr("Запустить")

  local cancel_x, cancel_y, cancel_w, cancel_h = 175, 145, 110, 32
  local hover_cancel = point_in_rect(gfx.mouse_x, gfx.mouse_y, cancel_x, cancel_y, cancel_w, cancel_h)
  if hover_cancel then
    gfx.set(0.32, 0.32, 0.35, 1)
  else
    gfx.set(0.25, 0.25, 0.28, 1)
  end
  gfx.rect(cancel_x, cancel_y, cancel_w, cancel_h, true)
  gfx.setfont(2, "Arial", 15, 0)
  gfx.set(0.85, 0.85, 0.85, 1)
  local c_w, c_h = gfx.measurestr("Отмена")
  gfx.x = cancel_x + (cancel_w - c_w) / 2
  gfx.y = cancel_y + (cancel_h - c_h) / 2
  gfx.drawstr("Отмена")

  local mouse_click = (gfx.mouse_cap & 1 == 1) and (last_mouse_cap & 1 == 0)
  last_mouse_cap = gfx.mouse_cap

  if mouse_click then
    if point_in_rect(gfx.mouse_x, gfx.mouse_y, opt1_x, opt1_y, opt1_w, opt1_h) then
      selected_option = 1
    elseif point_in_rect(gfx.mouse_x, gfx.mouse_y, opt2_x, opt2_y, opt2_w, opt2_h) then
      selected_option = 2
    elseif hover_btn then
      gfx.quit()
      run_scanner(selected_option == 2)
      return
    elseif hover_cancel then
      gfx.quit()
      return
    end
  end

  gfx.update()
  r.defer(gui_loop)
end

gfx.init("Сканер плагинов проекта", 430, 195, 0)
gui_loop()
