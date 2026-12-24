--[[
* gillionaire - what each character has up for sale on the auction house.
*
* The game only shows this while you look at your sales status, so it is kept
* track of. Nothing is ever sent; it listens to:
*   - 0x04E out / 0x04C in: a listing made or taken down, and the pages of the
*     sales status. Once every page has been seen, those are the listings.
*   - chat: "Your 'Powder boots' has sold to <name> for 19500 gil!"
*   - 0x04B in: gil or an unsold item taken from the delivery box
*
* config/addons/gillionaire/listings_<Name>.txt, one line each:
*
*   up <itemId> <1 stack, 0 single> <price> <os.time(), 0 = not known>
*   off <itemId> <price> <os.time()>     gone, its gil or item not collected yet
]]--

local items = require('libs.items')

local M = {}

local PAGE = 6                    -- listings on one page of the sales status
local LISTED_FOR = 10 * 86400     -- unsold items come back after 30 Vana'diel weeks, 9.6 days
local OFF_FOR = 60 * 86400        -- how long the delivery box is watched for the gil
local GIL = 0xFFFF                -- the item id gil has in the delivery box

local dir = '.'
local who = nil
local up = {}                     -- { id, stack, price, t }
local off = {}                    -- { id, price, t }
local saveAt = nil

--------------------------------------------------------------------------------
-- file
--------------------------------------------------------------------------------

local function Path() return ('%s/listings_%s.txt'):format(dir, who) end

function M.save()
    if who == nil or saveAt == nil then return end
    saveAt = nil
    local f = io.open(Path(), 'w')
    if f == nil then return end
    for _, l in ipairs(up) do f:write(('up %i %i %i %i\n'):format(l.id, l.stack and 1 or 0, l.price, l.t)) end
    for _, l in ipairs(off) do f:write(('off %i %i %i\n'):format(l.id, l.price, l.t)) end
    f:close()
end

local function Changed() saveAt = os.clock() + 1 end

local function Load(name)
    M.save()
    who, up, off = name, {}, {}
    local f = io.open(Path(), 'r')
    if f == nil then return end
    local text, now = f:read('*a') or '', os.time()
    f:close()
    for id, stack, price, t in text:gmatch('up (%d+) ([01]) (%d+) (%d+)') do
        t = tonumber(t)
        if t == 0 or now - t < LISTED_FOR then
            up[#up + 1] = { id = tonumber(id), stack = stack == '1', price = tonumber(price), t = t }
        end
    end
    for id, price, t in text:gmatch('off (%d+) (%d+) (%d+)') do
        if now - tonumber(t) < OFF_FOR then
            off[#off + 1] = { id = tonumber(id), price = tonumber(price), t = tonumber(t) }
        end
    end
end

--------------------------------------------------------------------------------
-- changes
--------------------------------------------------------------------------------

local pages = {}                  -- [page] = rows of the sales status seen so far

local function Off(i, price)
    local l = table.remove(up, i)
    off[#off + 1] = { id = l.id, price = price or l.price, t = os.time() }
    Changed()
end

-- a buyer gets the cheapest listing the bid covers
local function Cheapest(match, price)
    local best = nil
    for i, l in ipairs(up) do
        if match(l) and l.price <= price and (best == nil or l.price < up[best].price) then best = i end
    end
    return best
end

local function Sold(name, price)
    pages = {}
    local i = Cheapest(function(l) return items.called(l.id, name) end, price)
    if i ~= nil then Off(i, price) end
end

-- the gil of a sale was collected: one already known about, or one made while logged out
local function Collected(id, price)
    local best = nil
    for i, l in ipairs(off) do
        if l.id == id and l.price <= price and (best == nil or l.price > off[best].price) then best = i end
    end
    if best ~= nil then
        table.remove(off, best)
        Changed()
        return
    end
    pages = {}
    local i = Cheapest(function(l) return l.id == id end, price)
    if i ~= nil then table.remove(up, i) Changed() end
end

-- an unsold item came back
local function Returned(id, stack)
    for i, l in ipairs(off) do
        if l.id == id then table.remove(off, i) Changed() return end
    end
    pages = {}
    for i, l in ipairs(up) do
        if l.id == id and l.stack == stack then table.remove(up, i) Changed() return end
    end
end

local function TakenDown(row)
    pages = {}
    for i, l in ipairs(up) do
        if l.id == row.id and l.stack == row.stack and l.price == row.price then
            table.remove(up, i)
            Changed()
            return
        end
    end
end

-- every page was seen: those are the listings
local function Settle(last)
    local rows = {}
    for p = 1, last do
        for _, r in ipairs(pages[p]) do rows[#rows + 1] = r end
    end
    pages = {}
    for i = #up, 1, -1 do
        local l, found = up[i], nil
        for k, r in ipairs(rows) do
            if r.id == l.id and r.stack == l.stack and r.price == l.price then found = k break end
        end
        if found ~= nil then table.remove(rows, found) else Off(i) end
    end
    for _, r in ipairs(rows) do up[#up + 1] = { id = r.id, stack = r.stack, price = r.price, t = 0 } end
    Changed()
end

--------------------------------------------------------------------------------
-- the sales status, page by page
--------------------------------------------------------------------------------

local gather = nil                -- { t, rows = { [slot] = row }, n } the page being received
local pageText = nil              -- { t, page, of, n } what chat says about it

local function CheckPages()
    if gather ~= nil and pageText ~= nil and gather.n == pageText.n then
        local rows, p, of = {}, pageText.page, pageText.of
        for _, r in pairs(gather.rows) do rows[#rows + 1] = r end
        gather, pageText = nil, nil
        if p == 1 then pages = {} end
        pages[p] = rows
        if #rows < PAGE or p == of then
            for i = 1, p do if pages[i] == nil then return end end
            Settle(p)
        end
        return
    end
    local now = os.clock()
    if gather ~= nil and now - gather.t > 3 then gather = nil end
    if pageText ~= nil and now - pageText.t > 3 then pageText = nil end
end

-- "No results for page: 4": when the last page is exactly full, only this says so
local function PastTheEnd(last)
    if last < 1 then return end
    for i = 1, last do if pages[i] == nil or #pages[i] < PAGE then return end end
    Settle(last)
end

--------------------------------------------------------------------------------
-- packets and chat
--------------------------------------------------------------------------------

local function U8(d, at) return d:byte(at + 1) or 0 end
local function U16(d, at) return U8(d, at) + U8(d, at + 1) * 256 end
local function U32(d, at) return U16(d, at) + U16(d, at + 2) * 65536 end

local asked, placing = nil, nil   -- the listing being made: { slot, id, stack, price }
local shown = {}                  -- [slot] = row, the sales status page on screen
local removing = nil              -- { slot, row, t } a listing being taken down
local box = {}                    -- [slot] = { id, sub, count, sender } the delivery box

local function PacketOut(e)
    if e.id ~= 0x04E then return end
    local d, sub = e.data, U8(e.data, 4)
    if sub == 0x04 then
        asked = { slot = U8(d, 0x0C), id = U16(d, 0x0E) }
    elseif sub == 0x0B then
        placing = nil
        if asked ~= nil and asked.slot == U8(d, 0x0C) then
            placing, asked = asked, nil
            placing.price, placing.stack = U32(d, 0x08), U8(d, 0x10) == 0
        end
    elseif sub == 0x0C then
        local slot = U8(d, 0x05)
        removing = shown[slot] ~= nil and { slot = slot, row = shown[slot], t = os.clock() } or nil
    end
end

local function AuctionIn(d)
    local sub, slot, ok = U8(d, 0x04), U8(d, 0x05), U8(d, 0x06)
    if sub == 0x0B then
        if placing ~= nil and ok == 1 and placing.id > 0 then
            pages = {}
            up[#up + 1] = { id = placing.id, stack = placing.stack, price = placing.price, t = os.time() }
            Changed()
        end
        placing = nil
    elseif sub == 0x05 then
        -- a refusal ("try again in a little while") has a message here instead
        if slot == 0xFF and ok == 1 then gather, pageText, shown = { t = os.clock(), rows = {}, n = 0 }, nil, {} end
    elseif sub == 0x0C or sub == 0x0D then
        if U8(d, 0x14) == 3 then
            local row = { id = U16(d, 0x28), stack = U8(d, 0x2A) == 0, price = U32(d, 0x2C) }
            shown[slot] = row
            if sub == 0x0C and gather ~= nil then
                if gather.rows[slot] == nil then gather.n = gather.n + 1 end
                gather.rows[slot] = row
            end
        elseif sub == 0x0C and ok == 0 and removing ~= nil and removing.slot == slot and os.clock() - removing.t < 10 then
            TakenDown(removing.row)
            shown[slot], removing = nil, nil
        end
    end
end

local function BoxIn(d)
    local act, slot, ok = U8(d, 0x04), U8(d, 0x06), U8(d, 0x0C)
    if U8(d, 0x05) ~= 1 or slot > 7 then return end          -- 1: things sent to you
    if act == 0x01 or act == 0x06 then
        if #d < 0x3C or U16(d, 0x30) == 0 then
            if act == 0x01 then box[slot] = nil end
            return
        end
        box[slot] = { id = U16(d, 0x30), sub = U16(d, 0x2C), count = U32(d, 0x38), sender = d:sub(0x15, 0x16) }
    elseif act == 0x0A and ok == 1 then
        local b = box[slot]
        box[slot] = nil
        if b == nil or b.sender ~= 'AH' then return end
        if b.id ~= GIL then
            Returned(b.id, items.stack(b.id) > 1 and b.count > 1)
        elseif b.sub > 0 and b.count > 0 then
            Collected(b.sub, b.count)
        end
    end
end

function M.packet_out(e) pcall(PacketOut, e) end

function M.packet_in(e)
    if e.id == 0x04C then
        pcall(AuctionIn, e.data)
    elseif e.id == 0x04B then
        pcall(BoxIn, e.data)
    elseif e.id == 0x00A or e.id == 0x00B then
        asked, placing, removing, gather, pageText, shown, box, pages = nil, nil, nil, nil, nil, {}, {}, {}
    end
end

function M.text_in(msg)
    if msg:find("' has sold to ", 1, true) == nil and msg:find('Current page: ', 1, true) == nil
       and msg:find('No results for page: ', 1, true) == nil then return end
    -- without colors and a timestamp
    msg = msg:gsub('[\30\31].', ''):gsub('%c', ''):gsub('^%s*%[%d+:%d+:%d+%]%s*', ''):gsub('^%s+', '')
    local name, price = msg:match("^Your '(.+)' has sold to %S+ for ([%d,]+) gil")
    if name ~= nil then Sold(name, tonumber((price:gsub(',', '')))) return end
    local none = msg:match('^No results for page: (%d+) of %d+')
    if none ~= nil then PastTheEnd(tonumber(none) - 1) return end
    local p, of, n = msg:match('^Current page: (%d+) of (%d+)%. Showing (%d+) item')
    if p ~= nil then pageText = { t = os.clock(), page = tonumber(p), of = tonumber(of), n = tonumber(n) } end
end

--- every frame, with the name of the character logged in (or nil)
function M.tick(name)
    if name ~= nil and name ~= who then Load(name) end
    if gather ~= nil or pageText ~= nil then CheckPages() end
    if saveAt ~= nil and os.clock() >= saveAt then M.save() end
end

--- What a character has up for sale: { [itemId] = count }
function M.up(name)
    local out, now = {}, os.time()
    if who ~= name then return out end
    for _, l in ipairs(up) do
        if l.t == 0 or now - l.t < LISTED_FOR then
            out[l.id] = (out[l.id] or 0) + (l.stack and items.stack(l.id) or 1)
        end
    end
    return out
end

function M.configure(path) dir = path end

return M
