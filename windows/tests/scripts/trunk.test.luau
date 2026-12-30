--!strict
-- Your own clothes at the trunk of your last car, and after a save made in uniform.
local T = require("vise_test")
local Tenue = require("infiltration_tenue")
local Coffre = require("infiltration_coffre")
local Settings: any = require("undercover_settings")

local function car(speed: number, angle: number, rear_y: number)
    T.fake("PLAYER::GET_PLAYERS_LAST_VEHICLE", "h", 7)
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
    T.fake("ENTITY::IS_ENTITY_DEAD", "b", false)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 100, 200, 30)
    T.fake("ENTITY::GET_ENTITY_MODEL", "u64", 1234)
    T.fake("VEHICLE::IS_THIS_MODEL_A_CAR", "b", true)
    T.fake("ENTITY::GET_ENTITY_SPEED", "f32", speed)
    T.fake("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "v3", 100, rear_y, 30)
    T.fake("VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO", "f32", angle)
end

T.test("at the open trunk", function()
    car(0, 0.9, 197.7)
    T.truthy(Coffre.ici(100, 197, 30) ~= nil)
    T.truthy(Coffre.ici(100, 200, 30) == nil) -- beside the car
    T.truthy(Coffre.ici(100, 197, 34) == nil) -- one floor up
    T.truthy(Coffre.ici(300, 197, 30) == nil) -- far away
    Settings.trunk = false
    T.truthy(Coffre.ici(100, 197, 30) == nil)
    Settings.trunk = true
end)

T.test("no trunk", function()
    car(0, 0, 197.7)
    T.truthy(Coffre.ici(100, 197, 30) == nil) -- closed
    car(5, 0.9, 197.7)
    T.truthy(Coffre.ici(100, 197, 30) == nil) -- moving
    car(0, 0.9, 197.7)
    T.fake("VEHICLE::IS_THIS_MODEL_A_CAR", "b", false)
    T.truthy(Coffre.ici(100, 197, 30) == nil)
    car(0, 0.9, 197.7)
    T.fake("ENTITY::IS_ENTITY_DEAD", "b", true)
    T.truthy(Coffre.ici(100, 197, 30) == nil) -- wreck
end)

T.test("a car you did not drive last", function()
    car(0, 0.9, 197.7)
    T.fake("PLAYER::GET_PLAYERS_LAST_VEHICLE", "h", 0)
    T.fake("ITEMSETS::CREATE_ITEMSET", "i32", 3)
    T.fake("ENTITY::_GET_ENTITIES_NEAR_POINT", "i32", 1)
    T.fake("ITEMSETS::GET_ITEMSET_SIZE", "i32", 1)
    T.fake("ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET", "i32", 5)
    T.fake("MISC::_GET_VEHICLE_FROM_INDEXED_ITEM", "h", 9)
    T.fake("VEHICLE::IS_VEHICLE_STOLEN", "b", false)
    T.truthy(Coffre.ici(100, 197, 30) ~= nil) -- yours
    T.fake("VEHICLE::IS_VEHICLE_STOLEN", "b", true)
    T.truthy(Coffre.ici(100, 197, 30) == nil)
    T.fake("VEHICLE::IS_VEHICLE_STOLEN", "b", false)
    Settings.trunk_own_cars = false
    T.truthy(Coffre.ici(100, 197, 30) == nil)
    Settings.trunk_own_cars = true
end)

local function outfit(shirt: number, pants: number): any
    return {
        { kit = 1, var = 1, cat = vise.joaat("heads"), corps = true },
        { kit = shirt, var = 1, cat = vise.joaat("shirts"), corps = false },
        { kit = pants, var = 1, cat = vise.joaat("pants"), corps = false },
    }
end

T.test("own clothes that never came back", function()
    local saved = Tenue.ecrire(outfit(10, 11))
    local l = Tenue.perdue({ propres = saved }, outfit(20, 21))
    T.truthy(l ~= nil and #(l :: any) == 3)
    T.truthy(Tenue.perdue({ propres = saved }, outfit(10, 11)) == nil) -- worn
    T.truthy(Tenue.perdue({ propres = saved, pieds = true }, outfit(20, 21)) == nil) -- were back since
    T.truthy(Tenue.perdue({ propres = saved, pieds = true, rendu = true }, outfit(20, 21)) ~= nil) -- back, but not saved
    T.truthy(Tenue.perdue({ propres = saved, choisi = true }, outfit(20, 21)) == nil) -- changed at a wardrobe
    T.truthy(Tenue.perdue({ propres = saved }, nil) == nil)
    T.truthy(Tenue.perdue(nil, outfit(20, 21)) == nil)
end)

T.test("clothes given back, then the game closed without saving", function()
    local r = { propres = Tenue.ecrire(outfit(10, 11)), rendu = true }
    local function run(s: any, worn: any, times: number): string?
        local answer: string? = nil
        for _ = 1, times do
            answer = Tenue.rendue(r, worn, s) or answer
        end
        return answer
    end
    local s: any = { n = 0, charge = false }
    T.equal(run(s, outfit(20, 21), 3), nil)
    T.equal(run(s, outfit(20, 21), 1), "remettre") -- the loaded game has the old ones
    T.equal(run(s, outfit(10, 11), 50), nil) -- back on: nothing more to do
    T.equal(run(s, outfit(20, 21), 7), nil)
    T.equal(run(s, outfit(10, 11), 1), nil) -- only a moment
    T.equal(run(s, outfit(20, 21), 8), "choisi") -- changed at a wardrobe
    T.equal(run({ n = 0, charge = false }, outfit(10, 11), 8), "gardes") -- the loaded game has them
    r.rendu = false
    T.equal(run({ n = 0, charge = false }, outfit(20, 21), 20), nil)
end)
