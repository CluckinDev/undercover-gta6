--!strict
-- The whole mod on the standard VISE: it loads, ticks with a player, and answers the plugin without an error.
local T = require("vise_test")

T.test("loads and runs", function()
    T.fake("PLAYER::PLAYER_PED_ID", "h", 1)
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 100, 200, 30)
    T.wait(3000)
    vise.events.emit("undercover.jauge", { branche = true, direct = true, vus = "" })
    vise.events.emit("undercover.zones", { ids = "AAAA0001," })
    T.wait(3000)
    T.logged("jauge : prête")
end)
