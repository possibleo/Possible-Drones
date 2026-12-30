local Keys = {}

-- Codes from GetControlInstructionalButton
local NAMES <const> = {
    b_100 = 'Mouse 1', b_101 = 'Mouse 2', b_102 = 'Mouse 3', b_103 = 'Mouse 4', b_104 = 'Mouse 5',
    b_194 = 'Up', b_195 = 'Down', b_196 = 'Left', b_197 = 'Right',
    b_198 = 'Delete', b_199 = 'Esc', b_200 = 'Insert', b_201 = 'End',
    b_1000 = 'Shift', b_1002 = 'Tab', b_1003 = 'Enter', b_1004 = 'Backspace',
    b_1008 = 'Home', b_1009 = 'PgUp', b_1010 = 'PgDn', b_1012 = 'Caps',
    b_1013 = 'Ctrl', b_1015 = 'Alt', b_2000 = 'Space',
}

for n = 1, 12 do
    NAMES['b_' .. (169 + n)] = 'F' .. n
end

---@param control number a control index, or a keybind's hash
---@return string?
function Keys.getName(control)
    local button = GetControlInstructionalButton(0, control, true)

    return button:match('^t_(.+)') or NAMES[button]
end

return Keys
