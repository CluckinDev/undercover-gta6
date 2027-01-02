--!strict
-- Vos habits, aussi au coffre ouvert de la dernière voiture que vous avez conduite, ou d'une voiture à vous.
local Reglages = require("undercover_settings")
local Coffre = {}

local PORTE = 5 -- la porte du coffre
local PORTEE = 1.6 -- m autour du milieu de l'arrière
local AUCUN = string.rep("\0", 16)

local function appel(nom: string, sig: string, ...: any): (boolean, ...any)
    return pcall(vise.native.call, nom, sig, ...)
end
local function vrai(nom: string, sig: string, ...: any): boolean
    local ok, r = appel(nom, sig, ...)
    return ok and r == true
end

local arrieres: { [string]: number } = {} -- par modèle : du milieu à l'arrière, en m
local function arriere(modele: any): number
    local cle = tostring(modele)
    if arrieres[cle] == nil then
        local bas, haut = buffer.create(16), buffer.create(16)
        local ok = appel("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", modele, bas, haut)
        local n = if ok then -buffer.readf32(bas, 4) else 0
        if n < 0.5 or n > 8 or n ~= n then
            return 2.3 -- pas encore connu du jeu : une voiture moyenne, on redemandera
        end
        arrieres[cle] = n
    end
    return arrieres[cle]
end

type Place = { v: string, x: number, y: number, z: number }
local function existe(v: any): boolean
    return type(v) == "string" and #v == 16 and v ~= AUCUN and vrai("ENTITY::DOES_ENTITY_EXIST", "h->b", v)
end

-- Êtes-vous derrière cette voiture, à l'arrêt et le coffre ouvert ? Rend le milieu de l'arrière.
local function derriere(v: string, x: number, y: number, z: number): Place?
    if vrai("ENTITY::IS_ENTITY_DEAD", "h->b", v) then
        return nil
    end
    local okp, px, py = appel("ENTITY::GET_ENTITY_COORDS", "h,b->v3", v, true)
    if not okp or type(px) ~= "number" or (px - x) ^ 2 + (py - y) ^ 2 > 100 then
        return nil
    end
    local oko, angle = appel("VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO", "h,i32->f32", v, PORTE)
    if not oko or type(angle) ~= "number" or angle <= 0.1 then
        return nil
    end
    local okm, modele = appel("ENTITY::GET_ENTITY_MODEL", "h->u64", v)
    if not okm or not vrai("VEHICLE::IS_THIS_MODEL_A_CAR", "u64->b", modele) then
        return nil
    end
    local okv, vitesse = appel("ENTITY::GET_ENTITY_SPEED", "h->f32", v)
    if okv and type(vitesse) == "number" and vitesse > 0.5 then
        return nil
    end
    local oka, ax, ay, az = appel("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3", v, 0, -arriere(modele), 0)
    if not oka or type(ax) ~= "number" or (ax - x) ^ 2 + (ay - y) ^ 2 > PORTEE ^ 2 or math.abs(az - z) > 1.8 then
        return nil
    end
    return { v = v, x = ax, y = ay, z = az }
end

-- Le jeu ne dit pas à qui est une voiture : toute voiture non volée compte. L'inventaire de la voiture n'aide pas : une voiture
-- enregistrée n'en avait pas (31/12).
local dites: { [string]: boolean } = {}
local function a_vous(v: string): boolean
    local ok, volee = appel("VEHICLE::IS_VEHICLE_STOLEN", "h->b", v)
    if not dites[v] then
        dites[v] = true
        vise.log("infiltration: voiture au coffre ouvert, volée : " .. tostring(volee))
    end
    return ok and volee == false
end

-- Les voitures autour de vous. Pas GET_CLOSEST_VEHICLE : demandée sans cesse, elle peut faire planter le jeu.
local function autour(x: number, y: number, z: number): { string }
    local l: { string } = {}
    local ok, set = appel("ITEMSETS::CREATE_ITEMSET", "b->i32", true)
    if not ok or type(set) ~= "number" or set == 0 or set == -1 then
        return l
    end
    appel("ENTITY::_GET_ENTITIES_NEAR_POINT", "v3,f32,i32,i32->i32", x, y, z, 7.0, set, 2) -- 2 : véhicules
    local okn, n = appel("ITEMSETS::GET_ITEMSET_SIZE", "i32->i32", set)
    for i = 0, math.min(if okn and type(n) == "number" then n else 0, 16) - 1 do
        local oki, item = appel("ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET", "i32,i32->i32", i, set)
        local okh, v = false, nil :: any
        if oki then
            okh, v = appel("MISC::_GET_VEHICLE_FROM_INDEXED_ITEM", "i32->h", item)
        end
        if okh and existe(v) then
            table.insert(l, v)
        end
    end
    appel("ITEMSETS::DESTROY_ITEMSET", "i32->", set)
    return l
end

-- Le coffre ouvert derrière lequel vous êtes, ou nil.
function Coffre.ici(x: number, y: number, z: number): Place?
    if Reglages.trunk ~= true then
        return nil
    end
    local ok, v = appel("PLAYER::GET_PLAYERS_LAST_VEHICLE", "->h")
    local c = if ok and existe(v) then derriere(v, x, y, z) else nil
    if c ~= nil or Reglages.trunk_own_cars ~= true then
        return c
    end
    for _, w in autour(x, y, z) do
        c = derriere(w, x, y, z)
        if c ~= nil and a_vous(w) then
            return c
        end
    end
    return nil
end

return Coffre
