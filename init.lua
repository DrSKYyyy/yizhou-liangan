-- 2026 开源游戏开发大赛 ·《一舟两岸》Dora SSR 兼容入口
-- 通过 GodotNode 在 Dora SSR 内加载同目录下的 GodotGame（Godot 4.7 GDScript 工程）
local Dora = require("Dora")

local reason = Dora.GodotNode.getUnsupportedReason()
assert(reason == "", reason)

local width, height = 1280, 720
local game = assert(
    Dora.GodotNode("GodotGame", "", width, height, 3),
    "Could not create GodotNode. See the Dora log."
)
game:addTo(Dora.Director.ui)

game.anchor = Dora.Vec2(0.5, 0.5)

local ready = false
game:schedule(function()
    local size = Dora.View.size
    local scale = math.min(size.width / width, size.height / height)
    game.scaleX, game.scaleY = scale, scale
    if game.lastError ~= "" then
        print("Godot error: " .. game.lastError)
        game:removeFromParent()
        return true
    end
    if game.running and not ready then
        ready = true
        print("《一舟两岸》Godot 工程已在 Dora SSR 中启动")
    end
    return false
end)
