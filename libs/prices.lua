--[[
* gillionaire - what items last sold for on the auction house, from the public
* API of psxi.gg (https://www.psxi.gg/developers), and your own prices.
*
* All the items go into one request (500 to a request, if there are ever more).
* It is made by Windows' own curl.exe, running hidden, which writes the answer to
* a file; that is then read a few items per frame. The game never waits for it.
*
* The API key is kept in config/addons/gillionaire/api_key.txt and is sent to
* psxi.gg only. prices.txt next to it:
*
*   refreshed <os.time()>                   the last time every price came in
*   nodynamis                               Dynamis currency isn't counted
*   own <itemId> <gil>                      your price for something never sold
*   <itemId> <single> <stack> <os.time()>   last sales, 0 = never sold
]]--

local ffi = require('ffi')
local items = require('libs.items')

local M = {}

local SERVER    = 'horizonxi'    -- psxi.gg's name for the server
local URL       = 'https://www.psxi.gg/api/v1/market/%s/items?items=%s'
local BATCH     = 500            -- the most the API takes in one request
local GAP       = 10             -- seconds between requests
local TIMEOUT   = 40
local PER_FRAME = 25             -- items of the answer read per frame
local FRESH     = 1800           -- seconds a price is good for
local UNSOLD    = 7 * 86400      -- something never sold is asked for again after this

local dir = '.'
local key = nil                  -- the API key, '' = none
local sold = {}                  -- [itemId] = { single, stack, at }
local own = {}                   -- [itemId] = gil
local saveAt = nil               -- os.clock() at which to write prices.txt

local queue = {}                 -- batches of ids still to ask for
local job = nil                  -- the request on its way
local reading = nil              -- the answer being read: { text, pos, ids, got }
local nextAt = 0                 -- os.clock() before which nothing is sent

M.refreshed = nil                -- os.time() of the last refresh that got every price
M.noDynamis = { false }          -- the checkbox
M.note = nil                     -- why the last refresh failed
M.all, M.left = 0, 0             -- items asked for, and still to come
M.version = 0                    -- goes up when a price changes

--------------------------------------------------------------------------------
-- files
--------------------------------------------------------------------------------

local function Path(name) return dir .. '/' .. name end

local function ReadFile(name)
    local f = io.open(Path(name), 'rb')
    if f == nil then return nil end
    local s = f:read('*a')
    f:close()
    return s
end

local function WriteFile(name, s)
    local f = io.open(Path(name), 'wb')
    if f == nil then return false end
    f:write(s)
    f:close()
    return true
end

function M.save()
    saveAt = nil
    local out = {}
    if M.refreshed ~= nil then out[#out + 1] = ('refreshed %i'):format(M.refreshed) end
    if M.noDynamis[1] then out[#out + 1] = 'nodynamis' end
    for id, gil in pairs(own) do out[#out + 1] = ('own %i %.0f'):format(id, gil) end
    for id, p in pairs(sold) do out[#out + 1] = ('%i %i %i %i'):format(id, p.single, p.stack, p.at) end
    if #out > 0 then WriteFile('prices.txt', table.concat(out, '\n') .. '\n') end
end

local function SaveSoon() saveAt = os.clock() + 1 end

function M.load(path)
    dir = path
    for line in (ReadFile('prices.txt') or ''):gmatch('[^\r\n]+') do
        local id, one, stack, at = line:match('^(%d+) (%d+) (%d+) (%d+)$')
        local mine, gil = line:match('^own (%d+) (%d+)$')
        if id ~= nil then
            sold[tonumber(id)] = { single = tonumber(one), stack = tonumber(stack), at = tonumber(at) }
        elseif mine ~= nil then
            own[tonumber(mine)] = tonumber(gil)
        elseif line == 'nodynamis' then
            M.noDynamis[1] = true
        else
            M.refreshed = tonumber(line:match('^refreshed (%d+)$')) or M.refreshed
        end
    end
    key = (ReadFile('api_key.txt') or ''):gsub('%s+', '')
end

function M.has_key() return key ~= '' end

function M.set_key(text)
    key = (text or ''):gsub('%s+', '')
    M.note = nil
    nextAt = 0
    return WriteFile('api_key.txt', key)
end

--------------------------------------------------------------------------------
-- prices
--------------------------------------------------------------------------------

--- nil = not looked up yet, false = never sold on the auction house, else true
function M.known(id)
    local p = sold[id]
    if p == nil then return nil end
    return p.single > 0 or p.stack > 0
end

function M.own(id) return own[id] or 0 end

function M.set_own(id, gil)
    gil = math.max(0, math.floor(tonumber(gil) or 0))
    own[id] = gil > 0 and gil or nil
    M.version = M.version + 1
    SaveSoon()
end

--- What n of an item sell for, or nil when it has no price: full stacks at the
--- stack price and the rest one by one. If only one of the two ever sold, the
--- other is worked out from it.
function M.worth(id, n)
    local known = M.known(id)
    if known == nil then return nil end
    if known == false then return own[id] ~= nil and own[id] * n or nil end
    local p, size = sold[id], items.stack(id)
    local one = p.single > 0 and p.single or p.stack / size
    local stack = p.stack > 0 and size > 1 and p.stack or one * size
    return math.floor(math.floor(n / size) * stack + (n % size) * one)
end

--------------------------------------------------------------------------------
-- the request
--------------------------------------------------------------------------------

local bound = nil
local function Bind()
    if bound ~= nil then return bound end
    pcall(ffi.cdef, [[
        typedef struct gillionaire_si { uint32_t cb; char* r1; char* desk; char* title; uint32_t x, y, xs, ys, xc, yc, fill, flags; uint16_t show, r2; void* r3; void* hin; void* hout; void* herr; } gillionaire_si;
        typedef struct gillionaire_pi { void* hp; void* ht; uint32_t pid; uint32_t tid; } gillionaire_pi;
        int __stdcall gillionaire_CreateProcess(const char* app, char* cmd, void* pa, void* ta, int inh, uint32_t fl, void* env, const char* cwd, gillionaire_si* si, gillionaire_pi* pi) __asm__("CreateProcessA");
        uint32_t __stdcall gillionaire_Wait(void* h, uint32_t ms) __asm__("WaitForSingleObject");
        int __stdcall gillionaire_Close(void* h) __asm__("CloseHandle");
        int __stdcall gillionaire_Kill(void* h, uint32_t code) __asm__("TerminateProcess");
    ]])
    -- the cdef fails when an earlier load already made it, which is fine
    bound = pcall(function() return ffi.sizeof('gillionaire_si'), ffi.C.gillionaire_CreateProcess end)
    return bound
end

local function CleanUp()
    for _, name in ipairs({ 'request.conf', 'answer.json', 'answer.txt' }) do os.remove(Path(name)) end
end

local function Fail(why)
    queue, reading = {}, nil
    M.note = why
    nextAt = math.max(nextAt, os.clock() + GAP)
    SaveSoon()
end

local function Send(ids)
    if not key:match('^[%w_%-%.]+$') then return Fail('the API key has odd characters in it - paste it again in settings') end
    if not Bind() then return Fail('web requests do not work on this setup') end
    CleanUp()
    -- the key goes in a file, since any program can read a command line
    if not WriteFile('request.conf', ('url = "%s"\nheader = "Authorization: Bearer %s"\noutput = "%s"\ndump-header = "%s"\n')
        :format(URL:format(SERVER, table.concat(ids, ',')), key, Path('answer.json'), Path('answer.txt'))) then
        return Fail('could not write to ' .. dir)
    end
    local curl = (os.getenv('SystemRoot') or 'C:\\Windows') .. '\\System32\\curl.exe'
    local cmd = ('"%s" -s --max-time %i --compressed -K "%s"'):format(curl, TIMEOUT - 5, Path('request.conf'))
    local ok, started, process = pcall(function()
        local si, pi = ffi.new('gillionaire_si'), ffi.new('gillionaire_pi')
        si.cb = ffi.sizeof('gillionaire_si')
        si.flags, si.show = 1, 0            -- STARTF_USESHOWWINDOW, SW_HIDE
        local buf = ffi.new('char[?]', #cmd + 1, cmd)
        local r = ffi.C.gillionaire_CreateProcess(nil, buf, nil, nil, 0, 0x08000000, nil, nil, si, pi)    -- CREATE_NO_WINDOW
        if r ~= 0 then ffi.C.gillionaire_Close(pi.ht) end
        return r ~= 0, pi.hp
    end)
    if not ok or not started then
        CleanUp()
        return Fail('could not start curl.exe, which comes with Windows 10 and later')
    end
    job = { process = process, ids = ids, t = os.clock() }
end

local function Received(timedOut)
    local ids = job.ids
    pcall(ffi.C.gillionaire_Close, job.process)
    job = nil
    nextAt = os.clock() + GAP
    local headers, text = ReadFile('answer.txt') or '', ReadFile('answer.json') or ''
    CleanUp()

    local code
    for c in headers:gmatch('HTTP/[%d%.]+ (%d+)') do code = tonumber(c) end      -- the last one counts
    if timedOut or code == nil then return Fail('no answer from psxi.gg') end
    if code == 401 or code == 403 then return Fail('psxi.gg does not accept the API key - check it in settings') end
    if code == 429 then
        local wait = tonumber(headers:lower():match('retry%-after:%s*(%d+)')) or 60
        nextAt = os.clock() + wait
        return Fail(('too many requests to psxi.gg - try again in %i min'):format(math.ceil(wait / 60)))
    end
    if code ~= 200 then return Fail(('psxi.gg has a problem (HTTP %i) - try again later'):format(code)) end
    local _, at = text:find('"data"%s*:%s*%[')
    if at == nil then return Fail('could not read the answer from psxi.gg') end
    reading = { text = text, pos = at + 1, ids = ids, got = {} }
end

local function LastSale(ah, side)
    local s = ah:match('"' .. side .. '"%s*:%s*(%b{})')
    return s ~= nil and tonumber(s:match('"lastSale"%s*:%s*(%d+)')) or 0
end

local function ReadSome()
    local now = os.time()
    for _ = 1, PER_FRAME do
        local item, after = reading.text:match('^[%s,]*(%b{})()', reading.pos)
        if item == nil then
            -- the end of the list; what isn't on it has never sold
            for _, id in ipairs(reading.ids) do
                if not reading.got[id] then sold[id] = { single = 0, stack = 0, at = now } end
            end
            M.left = M.left - #reading.ids
            M.version = M.version + 1
            reading = nil
            if #queue == 0 then
                M.refreshed = now
                M.save()
            end
            return
        end
        reading.pos = after
        local id = tonumber(item:match('"itemId"%s*:%s*(%d+)'))
        local ah = item:match('"ah"%s*:%s*(%b{})') or ''
        if id ~= nil then
            sold[id] = { single = LastSale(ah, 'single'), stack = LastSale(ah, 'stack'), at = now }
            reading.got[id] = true
        end
    end
end

--- a refresh is under way
function M.busy() return job ~= nil or reading ~= nil or #queue > 0 end

--- Look up these items, except the ones whose price is recent enough.
function M.refresh(ids)
    if M.busy() then return end
    M.note = nil
    if not M.has_key() then M.note = 'enter your API key in settings first' return end
    local now, ask = os.time(), {}
    for _, id in ipairs(ids) do
        local p = sold[id]
        if p == nil or now - p.at >= (M.known(id) and FRESH or UNSOLD) then ask[#ask + 1] = id end
    end
    if #ask == 0 then
        M.refreshed = now
        M.save()
        return
    end
    local wait = nextAt - os.clock()
    if wait > 0 then M.note = ('wait %i more seconds before asking psxi.gg again'):format(math.ceil(wait)) return end
    table.sort(ask)
    for i, id in ipairs(ask) do
        if (i - 1) % BATCH == 0 then queue[#queue + 1] = {} end
        table.insert(queue[#queue], id)
    end
    M.all, M.left = #ask, #ask
end

--- every frame
function M.tick()
    local now = os.clock()
    if job ~= nil then
        local ok, r = pcall(ffi.C.gillionaire_Wait, job.process, 0)
        if ok and r == 0 then
            Received(false)
        elseif now - job.t > TIMEOUT then
            pcall(ffi.C.gillionaire_Kill, job.process, 1)
            Received(true)
        end
    elseif reading ~= nil then
        ReadSome()
    elseif #queue > 0 and now >= nextAt then
        Send(table.remove(queue, 1))
    end
    if saveAt ~= nil and now >= saveAt then M.save() end
end

function M.unload()
    if job ~= nil then
        pcall(ffi.C.gillionaire_Kill, job.process, 1)
        pcall(ffi.C.gillionaire_Close, job.process)
        job = nil
        CleanUp()
    end
    if saveAt ~= nil then M.save() end
end

return M
