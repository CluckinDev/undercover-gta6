--!strict
-- Your own clothes at the open trunk of a car.
local T = require("vise_test")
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
