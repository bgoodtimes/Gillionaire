--[[
* gillionaire - who has what.
*
* The game only knows the bags of the character that is logged in, so each one
* leaves a snapshot in config/addons/gillionaire/bags_<Name>.txt (on refresh,
* zoning, logout and unload) for the others to read:
*
*   gillionaire 1
*   at <os.time()>
*   gil <amount>
*   item <itemId> <count>
*   listed <itemId> <count>       up on the auction house
*   end
]]--

local listings = require('libs.listings')

local M = {}

-- bag, Safe, Storage, Locker, Satchel, Sack, Case, Safe 2 and the wardrobes;
-- not 3, which holds temporary items
local CONTAINERS = { 0, 1, 2, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16 }

local dir = '.'
local loading = false             -- zoning / logging in: the bags are still arriving
local loadT, finishT = 0, nil

function M.configure(path) dir = path end

--- the character logged in, or nil
function M.me()
    local e = GetPlayerEntity()
    local n = e ~= nil and e.Name or nil
    if n == nil or n == '' then return nil end
    return n
end

--- have the bags finished arriving since the last zone / login?
function M.ready()
    if loading then
        local now = os.clock()
        if (finishT ~= nil and now - finishT > 2) or now - loadT > 30 then loading = false end
    end
    return not loading
end

local function Read(name)
    local c = { name = name, at = os.time(), items = {}, listed = listings.up(name) }
    local inv = AshitaCore:GetMemoryManager():GetInventory()
    if inv == nil then return nil end
    for _, bag in ipairs(CONTAINERS) do
        for i = 1, (inv:GetContainerCountMax(bag) or 0) do
            local s = inv:GetContainerItem(bag, i)
            if s ~= nil and s.Id > 0 and s.Id < 65535 and s.Count > 0 then
                c.items[s.Id] = (c.items[s.Id] or 0) + s.Count
            end
        end
    end
    local gil = inv:GetContainerItem(0, 0)
    c.gil = gil ~= nil and gil.Count or 0
    return next(c.items) ~= nil and c or nil
end

local function Path(name) return ('%s/bags_%s.txt'):format(dir, name) end

local function Save(c)
    if not c.name:match('^%w+$') then return end
    local out = { 'gillionaire 1', 'at ' .. c.at, ('gil %i'):format(c.gil) }
    for id, n in pairs(c.items) do out[#out + 1] = ('item %i %i'):format(id, n) end
    for id, n in pairs(c.listed) do out[#out + 1] = ('listed %i %i'):format(id, n) end
    out[#out + 1] = 'end'
    -- written beside the old one and swapped in, so a crash can't leave half a file
    local path = Path(c.name)
    local f = io.open(path .. '.tmp', 'w')
    if f == nil then return end
    f:write(table.concat(out, '\n') .. '\n')
    f:close()
    os.remove(path)
    os.rename(path .. '.tmp', path)
end

local function Load(name)
    local f = io.open(Path(name), 'r')
    if f == nil then return nil end
    local text = f:read('*a')
    f:close()
    if not text:match('^gillionaire 1') or not text:match('\nend%s*$') then return nil end
    local c = {
        name = name, at = tonumber(text:match('\nat (%d+)')) or 0, gil = tonumber(text:match('\ngil (%d+)')) or 0,
        items = {}, listed = {},
    }
    for id, n in text:gmatch('\nitem (%d+) (%d+)') do c.items[tonumber(id)] = tonumber(n) end
    for id, n in text:gmatch('\nlisted (%d+) (%d+)') do c.listed[tonumber(id)] = tonumber(n) end
    return c
end

--- Every character, the one logged in first and up to date; nil when nobody is
--- (or the bags are still loading).
function M.all()
    local me = M.me()
    if me == nil or not M.ready() then return nil end
    local mine = Read(me)
    if mine == nil then return nil end
    Save(mine)
    local out, names = { mine }, {}
    local ok, files = pcall(ashita.fs.get_directory, dir, 'bags_.*\\.txt')
    for _, file in pairs(ok and files or {}) do
        local name = tostring(file):match('bags_(%w+)%.txt$')
        if name ~= nil and name ~= me then names[#names + 1] = name end
    end
    table.sort(names)
    for _, name in ipairs(names) do out[#out + 1] = Load(name) end
    return out
end

--- save the logged-in character for the others; silent when it can't
function M.snapshot()
    pcall(function()
        local me = M.me()
        local c = me ~= nil and M.ready() and Read(me) or nil
        if c then Save(c) end
    end)
end

function M.packet_in(e)
    if e.id == 0x00B then
        M.snapshot()              -- leaving the zone / logging out: the bags are still intact here
    elseif e.id == 0x00A then
        loading, loadT, finishT = true, os.clock(), nil
    elseif e.id == 0x01D and loading then
        finishT = os.clock()
    end
end

return M
