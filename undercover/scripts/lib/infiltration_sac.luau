--!strict
-- Un sac du jeu posé au sol, là où vos propres habits vous attendent.
local Sac = { coffre = require("infiltration_coffre").ici } -- rangé ici : Luau limite le nombre de variables du script

local MODELES = { "prop_am_con_bag_player_rucksack_01a", "prop_am_bag_player_duffle_gym_02a", "prop_am_con_bag_player_duffle_01a" }
local LOIN = 60.0 -- m : au-delà on ne pose rien, le jeu l'enlèverait
local ATTENTE, ESSAIS = 6.0, 3

local function appel(nom: string, sig: string, ...: any): (boolean, ...any)
    return pcall(vise.native.call, nom, sig, ...)
end
local function existe(h: string): boolean
    local ok, v = appel("ENTITY::DOES_ENTITY_EXIST", "h->b", h)
    return ok and v == true
end

local AUCUN = string.rep("\0", 16)
local modele: string? = nil
local nom_modele = "?"
local sac: string? = nil
local place: { x: number, y: number, z: number }? = nil -- là où il est (ou a été demandé)
local attente, essais, chrono = 0.0, 0, 0.0

local function choisir(): string?
    if modele == nil then
        for _, nom in MODELES do
            local m = vise.mm3_64(nom)
            local ok, v = appel("STREAMING::IS_MODEL_VALID", "u64->b", m)
            if ok and v == true then
                modele, nom_modele = m, nom
                break
            end
        end
    end
    return modele
end
local function trouver(m: string, x: number, y: number, z: number): string?
    for _, mission in { true, false } do
        local ok, h = appel("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h", x, y, z, 1.0, m, 0, mission)
        if ok and type(h) == "string" and #h == 16 and h ~= AUCUN and existe(h) then
            return h
        end
    end
    return nil
end
local function sol(x: number, y: number, z: number): number
    local b, n = buffer.create(16), buffer.create(16)
    local ok, oui = appel("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "v3,buf,buf->b", x, y, z + 0.3, b, n)
    local g = buffer.readf32(b, 0)
    return if ok and oui == true and math.abs(g - z) < 2.5 then g else z - 1
end
function Sac.enlever()
    local q = place
    if sac == nil and q ~= nil and modele ~= nil then
        sac = trouver(modele, q.x, q.y, q.z) -- demandé, arrivé depuis
    end
    if sac ~= nil and existe(sac) then
        appel("OBJECT::DELETE_OBJECT", "buf->", buffer.fromstring(sac))
    end
    sac, place, essais, attente = nil, nil, 0, 0
end

-- À chaque image. `ou` : la place voulue, ou nil s'il ne doit plus y avoir de sac. `d` : votre distance.
function Sac.suivre(dt: number, ou: { x: number, y: number, z: number }?, d: number, log: (string) -> ())
    chrono += dt
    if chrono < 0.25 then
        return
    end
    local pas = chrono
    chrono = 0
    local q = place
    if ou == nil or q ~= nil and (math.abs(q.x - ou.x) + math.abs(q.y - ou.y) > 0.01) then
        if q ~= nil then
            Sac.enlever()
        end
        if ou == nil then
            return
        end
        q = nil
    end
    if sac ~= nil then
        if existe(sac) then
            return
        end
        sac, place, essais, q = nil, nil, 0, nil -- parti avec le quartier : reposé à votre retour
    end
    if d > LOIN then
        return
    end
    local m = choisir()
    if m == nil then
        return
    end
    if q ~= nil then -- demandé : il arrive quand son modèle est chargé
        local h = trouver(m, q.x, q.y, q.z)
        if h ~= nil then
            sac = h
            appel("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true) -- sinon le jeu le retire hors de vue
            appel("OBJECT::PLACE_OBJECT_ON_GROUND_PROPERLY", "h,b,b->b", h, true, false)
            appel("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, true)
            log("sac posé avec vos habits (" .. nom_modele .. ")")
            return
        end
        attente += pas
        if attente < ATTENTE or essais >= ESSAIS then
            return
        end
    end
    local z = sol(ou.x, ou.y, ou.z)
    local ok, n = appel("VISE::_CREATE_OBJECT", "u64,v3,b->i32", m, ou.x, ou.y, z, false)
    if ok and n ~= 0 then
        place, attente = { x = ou.x, y = ou.y, z = z }, 0
        essais += 1
        if essais >= ESSAIS then
            log("sac : dernier essai")
        end
    end
end

return Sac
