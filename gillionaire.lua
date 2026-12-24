--[[
* gillionaire - what all your characters are worth together
* Copyright (C) 2026 bgoodtimes
*
* This program is free software: you can redistribute it and/or modify it under
* the terms of the GNU General Public License as published by the Free Software
* Foundation, either version 3 of the License, or (at your option) any later
* version. It comes with no warranty; see the LICENSE file for the full terms.
*
* Adds up the gil, the items and the auction house listings of your characters,
* at the last sale prices of psxi.gg. Prices are only looked up when Refresh is
* clicked. It never sends anything to the game server.
]]--

addon.name    = 'gillionaire'
addon.author  = 'bgoodtimes'
addon.version = '1.0'
addon.desc    = 'Adds up what all your characters are worth: gil, items and auction house listings.'

require('common')
local bit = require('bit')
local imgui = require('imgui')
local items = require('libs.items')
local prices = require('libs.prices')
local listings = require('libs.listings')
local characters = require('libs.characters')
local look = require('libs.look')

local ROWS = 100               -- items listed
local LETTERS = 66             -- width of the window

local isOpen = true
local settingsOpen = false
local keyText = { '' }         -- the box in settings; emptied once it is saved
local keySaved = false

local report = nil             -- see Build
local reportFor = nil          -- the character logged in when it was made
local reportV = nil            -- prices.version it was made with
local triedT = 0
local note = nil

--------------------------------------------------------------------------------
-- the report
--------------------------------------------------------------------------------

-- { chars, gil, items, listed, total, waiting = kinds not priced yet,
--   list = { { id, name, n, value, who } } by value, unsold = the same, never sold }
local function Build(chars)
    local r = { chars = chars, gil = 0, items = 0, listed = 0, total = 0, waiting = 0, list = {}, unsold = {} }
    local by = {}

    local function Count(c, id, n, isListed)
        if not items.sellable(id) or (prices.noDynamis[1] and items.dynamis(id)) then return 0 end
        local v = prices.worth(id, n)
        local row = by[id]
        if row == nil then
            row = { id = id, name = items.name(id), n = 0, value = 0, who = {} }
            by[id] = row
            local known = prices.known(id)
            if known == nil then r.waiting = r.waiting + 1 end
            if known == false then r.unsold[#r.unsold + 1] = row end
            if v ~= nil then r.list[#r.list + 1] = row end
        end
        row.n, row.value = row.n + n, row.value + (v or 0)
        row.who[#row.who + 1] = ('%s %i%s'):format(c.name, n, isListed and ' on the AH' or '')
        return v or 0
    end

    for _, c in ipairs(chars) do
        c.worth = 0
        local listed = 0
        for id, n in pairs(c.items) do c.worth = c.worth + Count(c, id, n, false) end
        for id, n in pairs(c.listed) do listed = listed + Count(c, id, n, true) end
        r.gil, r.items, r.listed = r.gil + c.gil, r.items + c.worth, r.listed + listed
        c.worth = c.worth + listed
    end
    r.total = r.gil + r.items + r.listed
    table.sort(r.list, function(a, b)
        if a.value ~= b.value then return a.value > b.value end
        return a.id < b.id
    end)
    table.sort(r.unsold, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        return a.id < b.id
    end)
    reportV = prices.version
    return r
end

local function Refresh()
    note = nil
    if characters.me() == nil then note = 'log a character in first' return end
    local chars = characters.all()
    if chars == nil then note = 'your bags are still loading - try again in a few seconds' return end
    report, reportFor = Build(chars), characters.me()

    local ids, seen = {}, {}
    for _, c in ipairs(chars) do
        for _, part in ipairs({ c.items, c.listed }) do
            for id in pairs(part) do
                if not seen[id] and items.sellable(id) then ids[#ids + 1] = id end
                seen[id] = true
            end
        end
    end
    prices.refresh(ids)
end

-- Every frame. After a load or on another character the report is made from the
-- prices on file; after that only when a price has changed.
local function Tick()
    local me = characters.me()
    listings.tick(me)
    prices.tick()
    if me ~= nil and me ~= reportFor and prices.refreshed ~= nil and os.clock() - triedT > 1 then
        triedT = os.clock()
        local chars = characters.all()
        if chars ~= nil then report, reportFor = Build(chars), me end
    elseif report ~= nil and reportV ~= prices.version then
        report = Build(report.chars)
    end
end

--------------------------------------------------------------------------------
-- the window
--------------------------------------------------------------------------------

local function AgeText(at)
    local s = math.max(0, os.time() - at)
    if s < 60 then return 'just now' end
    if s < 3600 then return ('%im ago'):format(math.floor(s / 60)) end
    if s < 86400 then return ('%ih ago'):format(math.floor(s / 3600)) end
    return ('%id ago'):format(math.floor(s / 86400))
end

local function Cell(text, color)
    imgui.TableNextColumn()
    imgui.TextColored(color or look.TEXT, text)
end

-- as wide as the card it is in, so nothing is ever cut off
local function Table(id, flags, height, cols)
    flags = bit.bor(ImGuiTableFlags_RowBg, ImGuiTableFlags_SizingStretchProp, flags)
    if not imgui.BeginTable(id, #cols, flags, { 0, height }) then return false end
    if height > 0 then imgui.TableSetupScrollFreeze(0, 1) end
    for _, c in ipairs(cols) do imgui.TableSetupColumn(c[1], ImGuiTableColumnFlags_WidthStretch, c[2]) end
    imgui.TableHeadersRow()
    return true
end

local function DrawSettings()
    look.card('settings', 'Settings')
    imgui.Text('psxi.gg API key')
    imgui.PushItemWidth(330)
    local entered = imgui.InputText('##key', keyText, 128, bit.bor(ImGuiInputTextFlags_Password, ImGuiInputTextFlags_EnterReturnsTrue))
    imgui.PopItemWidth()
    imgui.SameLine()
    if (imgui.Button('Save##key') or entered) and keyText[1]:find('%S') ~= nil then
        keySaved = prices.set_key(keyText[1])
        keyText[1] = ''
    end
    if keySaved then
        look.dim('saved - click Refresh')
    elseif prices.has_key() then
        look.dim('a key is saved; paste another one to replace it')
    else
        look.wrapped('Free: make an account on psxi.gg, then Settings > Account > API Access. Paste it here with Ctrl+V.', look.DIM)
    end
    look.end_card()
end

local function DrawTotal()
    look.card('total', 'Net worth')
    if report ~= nil then
        imgui.TextColored(look.ACCENT, items.gil(report.total))
        look.dim(('gil %s   items %s   on the AH %s'):format(items.gil(report.gil), items.gil(report.items), items.gil(report.listed)))
    else
        look.dim('Refresh adds up the gil and items of all your characters.')
    end
    if prices.busy() then
        imgui.TextColored(look.WARN, ('getting prices: %i of %i items'):format(prices.all - prices.left, prices.all))
    else
        if imgui.SmallButton('Refresh##refresh') then
            keySaved = false
            Refresh()
            if not prices.has_key() then settingsOpen = true end
        end
        if prices.refreshed ~= nil then
            imgui.SameLine()
            look.dim('refreshed ' .. AgeText(prices.refreshed))
        end
    end
    if report ~= nil and imgui.Checkbox('Exclude Dynamis Currency##dynamis', prices.noDynamis) then
        report = Build(report.chars)
        prices.save()
    end
    local problem = note or prices.note
    if problem ~= nil then look.wrapped(problem, look.WARN) end
    look.end_card()
end

local function DrawCharacters()
    look.card('characters', 'Characters')
    if Table('##characters', 0, 0, { { 'Name', 24 }, { 'Gil', 24 }, { 'Items', 24 }, { 'Total', 24 }, { 'As of', 16 } }) then
        for _, c in ipairs(report.chars) do
            imgui.TableNextRow()
            Cell(c.name)
            Cell(items.gil(c.gil))
            Cell(items.gil(c.worth))
            Cell(items.gil(c.gil + c.worth), look.ACCENT)
            Cell(AgeText(c.at), look.DIM)
        end
        imgui.EndTable()
    end
    if #report.chars == 1 then look.dim('Your other characters show up here once each has logged in.') end
    look.end_card()
end

local function DrawItems()
    look.card('items', 'Worth the most')
    if #report.list > 0 and Table('##items', ImGuiTableFlags_ScrollY, 300, { { 'Item', 57 }, { 'Count', 16 }, { 'Value', 27 } }) then
        for i = 1, math.min(ROWS, #report.list) do
            local row = report.list[i]
            imgui.TableNextRow()
            Cell(row.name)
            if imgui.IsItemHovered() then imgui.SetTooltip(table.concat(row.who, '\n')) end
            Cell(tostring(row.n))
            Cell(items.gil(row.value))
        end
        imgui.EndTable()
    end
    if report.waiting > 0 then look.dim(('not priced yet: %i'):format(report.waiting)) end
    look.end_card()
end

local function DrawUnsold()
    if #report.unsold == 0 then return end
    look.card('unsold', 'No AH sale on record')
    look.dim('Type what one is worth to count it. 0 = left out of the total.')
    imgui.PushItemWidth(130)
    for _, row in ipairs(report.unsold) do
        local gil = { prices.own(row.id) }
        if imgui.InputInt(('%s##own%i'):format(row.name, row.id), gil, 0, 0) then prices.set_own(row.id, gil[1]) end
        if imgui.IsItemHovered() then imgui.SetTooltip(table.concat(row.who, '\n')) end
    end
    imgui.PopItemWidth()
    look.end_card()
end

local function ScreenHeight()
    local ok, h = pcall(function() return imgui.GetIO().DisplaySize.y end)
    return ok and tonumber(h) or 1080
end

local function Draw()
    -- as tall as what is in it, up to the height of the screen; then it scrolls
    local width = imgui.CalcTextSize('A') * LETTERS
    imgui.SetNextWindowSizeConstraints({ width, 0 }, { width, ScreenHeight() - 40 })
    imgui.SetNextWindowSize({ width, 0 }, ImGuiCond_Always)
    if imgui.Begin('Gillionaire', nil, bit.bor(ImGuiWindowFlags_NoTitleBar, ImGuiWindowFlags_NoResize)) then
        imgui.TextColored(look.ACCENT, 'GILLIONAIRE')
        imgui.SameLine(width - 152)
        if imgui.SmallButton('settings##open') then settingsOpen, keySaved = not settingsOpen, false end
        imgui.SameLine(width - 46)
        if imgui.SmallButton('x##close') then isOpen = false end
        imgui.Separator()
        imgui.Spacing()

        if settingsOpen then DrawSettings() end
        DrawTotal()
        if report ~= nil then
            DrawCharacters()
            DrawItems()
            DrawUnsold()
        end
    end
    imgui.End()
end

--------------------------------------------------------------------------------
-- events
--------------------------------------------------------------------------------

do
    local dir = tostring(AshitaCore:GetInstallPath()):gsub('\\', '/'):gsub('/+$', '') .. '/config/addons/gillionaire'
    if not ashita.fs.exists(dir) then ashita.fs.create_directory(dir) end
    prices.load(dir)
    listings.configure(dir)
    characters.configure(dir)
    look.load_font()
    settingsOpen = not prices.has_key()
end

ashita.events.register('d3d_present', 'present_cb', function()
    Tick()
    if not isOpen then return end
    look.push()
    Draw()
    look.pop()
end)

-- these only listen; nothing is blocked or changed
ashita.events.register('packet_in', 'packet_in_cb', function(e)
    listings.packet_in(e)
    characters.packet_in(e)
end)

ashita.events.register('packet_out', 'packet_out_cb', function(e) listings.packet_out(e) end)

ashita.events.register('text_in', 'text_in_cb', function(e)
    if not e.injected then listings.text_in(e.message or '') end
end)

ashita.events.register('command', 'command_cb', function(e)
    local cmd = (e.command:args()[1] or ''):lower()
    if cmd ~= '/gillionaire' and cmd ~= '/gill' then return end
    e.blocked = true
    isOpen = not isOpen
end)

ashita.events.register('unload', 'unload_cb', function()
    characters.snapshot()
    listings.save()
    prices.unload()
end)
