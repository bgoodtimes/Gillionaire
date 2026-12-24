--[[
* gillionaire - colors, font and the rounded cards
]]--

local bit = require('bit')
local imgui = require('imgui')

local M = {}

M.ACCENT = { 0.36, 0.85, 0.98, 1.0 }
M.TEXT   = { 0.90, 0.94, 0.98, 1.0 }
M.DIM    = { 0.56, 0.65, 0.74, 1.0 }
M.WARN   = { 0.95, 0.75, 0.35, 1.0 }

local BORDER = { 0.36, 0.85, 0.98, 0.45 }
local DARK, MID   = { 0.055, 0.075, 0.115, 0.80 }, { 0.085, 0.115, 0.165, 1.0 }
local LIGHT, HIGH = { 0.12, 0.165, 0.23, 1.0 }, { 0.16, 0.22, 0.30, 1.0 }
local CARD = { 0.085, 0.115, 0.165, 0.55 }

local colors = {
    { ImGuiCol_WindowBg, DARK }, { ImGuiCol_ChildBg, { 0, 0, 0, 0 } }, { ImGuiCol_PopupBg, MID },
    { ImGuiCol_Border, BORDER }, { ImGuiCol_Separator, HIGH }, { ImGuiCol_Text, M.TEXT },
    { ImGuiCol_FrameBg, MID }, { ImGuiCol_FrameBgHovered, LIGHT }, { ImGuiCol_FrameBgActive, HIGH },
    { ImGuiCol_Button, MID }, { ImGuiCol_ButtonHovered, LIGHT }, { ImGuiCol_ButtonActive, HIGH },
    { ImGuiCol_CheckMark, M.ACCENT },
    { ImGuiCol_ScrollbarBg, MID }, { ImGuiCol_ScrollbarGrab, HIGH },
    { ImGuiCol_ScrollbarGrabHovered, BORDER }, { ImGuiCol_ScrollbarGrabActive, M.ACCENT },
}
local vars = {
    { ImGuiStyleVar_WindowPadding, { 14, 12 } }, { ImGuiStyleVar_FramePadding, { 10, 5 } },
    { ImGuiStyleVar_ItemSpacing, { 8, 7 } },
    { ImGuiStyleVar_WindowRounding, 12 }, { ImGuiStyleVar_ChildRounding, 10 },
    { ImGuiStyleVar_FrameRounding, 10 }, { ImGuiStyleVar_PopupRounding, 10 },
    { ImGuiStyleVar_ScrollbarRounding, 10 }, { ImGuiStyleVar_GrabRounding, 10 },
    { ImGuiStyleVar_WindowBorderSize, 1 }, { ImGuiStyleVar_ChildBorderSize, 1 }, { ImGuiStyleVar_FrameBorderSize, 1 },
}

local font = nil
local CARD_FLAGS = bit.bor(ImGuiChildFlags_Borders or ImGuiChildFlags_Border or 1, ImGuiChildFlags_AutoResizeY or 0)

--- Load the font, a standard one of Windows 10 and later. Only while the addon
--- loads: adding a font in the middle of a frame can crash the game.
function M.load_font()
    local win = (os.getenv('SystemRoot') or 'C:/Windows'):gsub('\\', '/')
    local ok, f = pcall(imgui.AddFontFromFileTTF, win .. '/Fonts/bahnschrift.ttf', 18)
    font = ok and f or nil
end

function M.push()
    for _, c in ipairs(colors) do imgui.PushStyleColor(c[1], c[2]) end
    for _, v in ipairs(vars) do imgui.PushStyleVar(v[1], v[2]) end
    if font ~= nil then imgui.PushFont(font) end
end

function M.pop()
    if font ~= nil then imgui.PopFont() end
    imgui.PopStyleVar(#vars)
    imgui.PopStyleColor(#colors)
end

function M.card(id, title)
    imgui.PushStyleColor(ImGuiCol_ChildBg, CARD)
    imgui.BeginChild(id, { 0, 0 }, CARD_FLAGS)
    imgui.PopStyleColor()
    imgui.TextColored(M.ACCENT, title:upper())
end

function M.end_card()
    imgui.EndChild()
    imgui.Spacing()
end

function M.dim(text) imgui.TextColored(M.DIM, text) end

--- a line that may be too long for the window
function M.wrapped(text, color)
    imgui.PushTextWrapPos(0)
    imgui.TextColored(color, text)
    imgui.PopTextWrapPos()
end

return M
