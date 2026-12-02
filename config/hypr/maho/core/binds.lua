-- Maho OS stable muscle-memory bindings.

local mainMod = "SUPER"

local function readFirstLine(path)
    local file = io.open(path, "r")
    if not file then
        return ""
    end
    local value = file:read("*l") or ""
    file:close()
    return value
end

local home = os.getenv("HOME") or ""
local keyboardLightHelper = home .. "/.local/bin/maho-kbdlight"
local helperProbe = io.open(keyboardLightHelper, "r")
local hasKeyboardLightHelper = helperProbe ~= nil
if helperProbe then
    helperProbe:close()
end
local acerKeyboardLightQuirk =
    readFirstLine("/sys/class/dmi/id/sys_vendor") == "Acer"
    and readFirstLine("/sys/class/dmi/id/product_name") == "Predator PHN16-72"
    and hasKeyboardLightHelper

-- Applications.
hl.bind(
    mainMod .. " + CTRL + RETURN",
    hl.dsp.exec_cmd([[$HOME/.local/bin/maho-launcher toggle]])
)
hl.bind(mainMod .. " + SHIFT + S", hl.dsp.exec_cmd([["$HOME/.local/bin/screenshot-select-copy"]]))
-- Bind the physical Print Screen key regardless of keysym mapping.
hl.bind("code:107", hl.dsp.exec_cmd([["$HOME/.local/bin/screenshot-copy"]]))
hl.bind(mainMod .. " + RETURN", hl.dsp.exec_cmd("kitty"))
hl.bind(mainMod .. " + B", hl.dsp.exec_cmd("firefox"))
hl.bind(mainMod .. " + E", hl.dsp.exec_cmd([["$HOME/.local/bin/maho-files" run "$HOME"]]))
hl.bind(
    mainMod .. " + CTRL + SHIFT + S",
    hl.dsp.exec_cmd([["$HOME/.local/bin/maho-settings" toggle]])
)
hl.bind(
    mainMod .. " + SPACE",
    hl.dsp.exec_cmd([[quickshell ipc -p "$HOME/.config/quickshell/maho-shell/shell.qml" call edge toggle]])
)

-- Notification center.
-- maho-notify-bind:begin
hl.bind(
    mainMod .. " + SHIFT + N",
    hl.dsp.exec_cmd([["$HOME/.local/bin/maho-notify" toggle-center]])
)
-- maho-notify-bind:end

-- Clipboard history.
-- maho-clipboard-bind:begin
hl.bind(
    mainMod .. " + V",
    hl.dsp.exec_cmd([["$HOME/.local/bin/maho-clipboard"]])
)
-- maho-clipboard-bind:end

-- Direct Maho Link connectivity shortcuts.
-- maho-link-shortcuts:begin
hl.bind(
    mainMod .. " + SHIFT + W",
    hl.dsp.exec_cmd([["$HOME/.local/bin/maho-link" toggle wifi]])
)
hl.bind(
    mainMod .. " + SHIFT + B",
    hl.dsp.exec_cmd([["$HOME/.local/bin/maho-link" toggle bluetooth]])
)
-- maho-link-shortcuts:end

hl.bind(
    mainMod .. " + W",
    hl.dsp.exec_cmd([["$HOME/.local/bin/qs-wallpaper-picker"]])
)

-- Secure session lock. The managed markers are also used by the standalone
-- Maho Lock installer so the live binding can be upgraded or removed safely.
-- maho-lock-bind:begin
hl.bind(
    mainMod .. " + CTRL + L",
    hl.dsp.exec_cmd([["$HOME/.local/bin/maho-lock"]])
)
hl.bind(
    mainMod .. " + CTRL + SHIFT + L",
    hl.dsp.exec_cmd([["$HOME/.local/bin/maho-lock" --customize]])
)
-- maho-lock-bind:end

-- Power & Session. This opens the standalone Maho Power surface; the same
-- PowerSession view is also embedded in expanded Maho Edge.
-- maho-power-bind:begin
hl.bind(
    mainMod .. " + SHIFT + P",
    hl.dsp.exec_cmd([["$HOME/.local/bin/maho-power" toggle]])
)
-- maho-power-bind:end

-- Laptop media keys. On laptops the Fn layer normally reaches Hyprland as
-- XF86 keysyms rather than as a literal Fn+F-key chord. These bindings mutate
-- the real system services; Maho Shell observes those service changes and
-- raises its transient volume/brightness OSD automatically.
hl.bind(
    "XF86AudioRaiseVolume",
    hl.dsp.exec_cmd([[wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+]]),
    { repeating = true }
)

hl.bind(
    "XF86AudioLowerVolume",
    hl.dsp.exec_cmd([[wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-]]),
    { repeating = true }
)

hl.bind(
    "XF86AudioMute",
    hl.dsp.exec_cmd([[wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle]])
)

hl.bind(
    "XF86AudioMicMute",
    hl.dsp.exec_cmd([[wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle]])
)

hl.bind(
    "XF86MonBrightnessUp",
    hl.dsp.exec_cmd([[brightnessctl set 5%+]]),
    { repeating = true }
)

hl.bind(
    "XF86MonBrightnessDown",
    hl.dsp.exec_cmd([[brightnessctl set 5%-]]),
    { repeating = true }
)

-- Acer Predator PHN16-72 firmware reports the keyboard-light keys as
-- touchpad ON/OFF. Register the quirk only on that exact model and only when
-- the machine-local reconciler exists, so other systems retain normal keys.
if acerKeyboardLightQuirk then
    hl.bind(
        "XF86TouchpadOff",
        hl.dsp.exec_cmd([["$HOME/.local/bin/maho-kbdlight" down]])
    )
    hl.bind(
        "XF86TouchpadOn",
        hl.dsp.exec_cmd([["$HOME/.local/bin/maho-kbdlight" up]])
    )
end

-- Window basics.
hl.bind(mainMod .. " + Q", hl.dsp.window.close())

hl.bind(
    mainMod .. " + F",
    function()
        local active = hl.get_active_window()

        -- Chromium hides its tab strip when the client is told it is fullscreen.
        -- Keep Brave client-normal while Hyprland gives it the full monitor.
        if active and active.class == "brave-browser" then
            hl.dispatch(hl.dsp.window.fullscreen_state({
                internal = 2,
                client = 0,
                action = "toggle",
            }))
            return
        end

        hl.dispatch(hl.dsp.window.fullscreen({
            mode = "fullscreen",
            action = "toggle",
        }))
    end
)

hl.bind(
    mainMod .. " + M",
    hl.dsp.window.fullscreen({
        mode = "maximized",
        action = "toggle",
    })
)

hl.bind(
    mainMod .. " + T",
    hl.dsp.window.float({ action = "toggle" })
)

-- Focus.
hl.bind(mainMod .. " + left",  hl.dsp.focus({ direction = "left" }))
hl.bind(mainMod .. " + right", hl.dsp.focus({ direction = "right" }))
hl.bind(mainMod .. " + up",    hl.dsp.focus({ direction = "up" }))
hl.bind(mainMod .. " + down",  hl.dsp.focus({ direction = "down" }))

-- Keyboard resizing.
hl.bind(
    mainMod .. " + SHIFT + right",
    hl.dsp.window.resize({ x = 100, y = 0, relative = true })
)

hl.bind(
    mainMod .. " + SHIFT + left",
    hl.dsp.window.resize({ x = -100, y = 0, relative = true })
)

hl.bind(
    mainMod .. " + SHIFT + down",
    hl.dsp.window.resize({ x = 0, y = 100, relative = true })
)

hl.bind(
    mainMod .. " + SHIFT + up",
    hl.dsp.window.resize({ x = 0, y = -100, relative = true })
)

-- Mouse move / resize.
hl.bind(
    mainMod .. " + mouse:272",
    hl.dsp.window.drag(),
    { mouse = true }
)

hl.bind(
    mainMod .. " + mouse:273",
    hl.dsp.window.resize(),
    { mouse = true }
)

-- Swap tiled windows.
hl.bind(
    mainMod .. " + ALT + left",
    hl.dsp.window.swap({ direction = "left" })
)

hl.bind(
    mainMod .. " + ALT + right",
    hl.dsp.window.swap({ direction = "right" })
)

hl.bind(
    mainMod .. " + ALT + up",
    hl.dsp.window.swap({ direction = "up" })
)

hl.bind(
    mainMod .. " + ALT + down",
    hl.dsp.window.swap({ direction = "down" })
)

-- Dwindle.
hl.bind(mainMod .. " + J", hl.dsp.layout("togglesplit"))
hl.bind(mainMod .. " + K", hl.dsp.layout("swapsplit"))

-- Groups.
hl.bind(mainMod .. " + G", hl.dsp.group.toggle())

-- Alt+Tab.
hl.bind(
    "ALT + Tab",
    function()
        hl.dispatch(hl.dsp.window.cycle_next())
        hl.dispatch(hl.dsp.window.alter_zorder({ mode = "top" }))
    end,
    { repeating = true }
)

-- Workspaces 1..10.
for i = 1, 10 do
    local key = tostring(i % 10)

    hl.bind(
        mainMod .. " + " .. key,
        hl.dsp.focus({ workspace = i })
    )

    hl.bind(
        mainMod .. " + SHIFT + " .. key,
        hl.dsp.window.move({
            workspace = i,
            follow = true,
        })
    )
end

hl.bind(
    mainMod .. " + Tab",
    hl.dsp.focus({ workspace = "m+1" })
)

hl.bind(
    mainMod .. " + SHIFT + Tab",
    hl.dsp.focus({ workspace = "m-1" })
)

hl.bind(
    mainMod .. " + mouse_down",
    hl.dsp.focus({ workspace = "e+1" })
)

hl.bind(
    mainMod .. " + mouse_up",
    hl.dsp.focus({ workspace = "e-1" })
)

hl.bind(
    mainMod .. " + CTRL + down",
    hl.dsp.focus({ workspace = "empty" })
)

hl.bind(
    mainMod .. " + CTRL + R",
    hl.dsp.exec_cmd("hyprctl reload")
)
