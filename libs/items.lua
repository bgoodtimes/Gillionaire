--[[
* gillionaire - item names, stack sizes, and what can be sold at all
]]--

local bit = require('bit')

local M = {}

local UNSELLABLE = 0x4040     -- item flags: not allowed on the auction house (0x40), Ex (0x4000)
local DYNAMIS_FIRST, DYNAMIS_LAST = 1449, 1457     -- shells, coins and byne bills, all three sizes

local cache = {}

local function First(t) return t ~= nil and t[1] ~= nil and t[1] ~= '' and t[1] or nil end

local function Item(id)
    local c = cache[id]
    if c ~= nil then return c end
    local it = AshitaCore:GetResourceManager():GetItemById(id)
    if it == nil then return { name = '#' .. tostring(id), stack = 1, sellable = true } end
    c = {
        name = First(it.Name) or ('#' .. tostring(id)),
        log = First(it.LogNameSingular),
        stack = math.max(1, tonumber(it.StackSize) or 1),
        sellable = bit.band(tonumber(it.Flags) or 0, UNSELLABLE) == 0,
    }
    cache[id] = c
    return c
end

function M.name(id) return Item(id).name end
function M.stack(id) return Item(id).stack end
function M.sellable(id) return Item(id).sellable end
function M.dynamis(id) return id >= DYNAMIS_FIRST and id <= DYNAMIS_LAST end

--- is this what chat calls the item?
function M.called(id, name)
    local it = Item(id)
    name = name:lower()
    return it.name:lower() == name or (it.log ~= nil and it.log:lower() == name)
end

--- 1234567 -> "1,234,567g"
function M.gil(n)
    local s = ('%.0f'):format(math.floor(n))
    local k
    repeat s, k = s:gsub('^(%d+)(%d%d%d)', '%1,%2') until k == 0
    return s .. 'g'
end

return M
