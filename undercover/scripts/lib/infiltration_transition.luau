--!strict
-- Le changement de tenue, caché par une transition du jeu : dehors, la montée au ciel des voitures commandées (choisie
-- le 28/12) ; à l'intérieur, ou si elle ne part pas, le fondu au noir.
local Transition = {}

local CLE = vise.joaat("undercover_tenue")
local MAX_NOIR = 10.0 -- s : au-delà, on rend l'image quoi qu'il arrive
local REPOS = 7 -- étape du jeu quand aucune montée n'est en cours ; 1 : elle monte, 2 à 4 : en haut, 5 : elle redescend

local function appel(nom: string, sig: string, ...: any): (boolean, ...any)
    return pcall(vise.native.call, nom, sig, ...)
end
local function noir(): boolean
    local ok, v = appel("CAMERA::IS_SCREEN_FADED_OUT", "->b")
    return ok and v == true
end
local function etape(): number?
    local ok, e = appel("STREAMING::_GET_INTER_CHARACTER_SWITCH_STATE", "->i32")
    return if ok and type(e) == "number" then e else nil
end

type Cours = { t: number, vu: boolean, ciel: boolean, parti: boolean }
local cours: Cours? = nil
local ecrire: (string) -> () = function() end

local function fondu()
    -- La demande est rendue par « finir », sur le même fil du jeu.
    local ok, err = appel("CAMERA::_INITIATE_SCREEN_FADE_OUT", "u32,i32,i32,i32,i32,b,i32,i32->", CLE, 400, 0, 0, 0, false, 0, 0)
    if ok then
        cours = { t = 0, vu = false, ciel = false, parti = true }
        ecrire("transition : fondu au noir")
    else
        cours = nil
        ecrire("transition : aucune (" .. tostring(err) .. ")")
    end
end
local function monter(): boolean
    local ok, ped = appel("PLAYER::PLAYER_PED_ID", "->h")
    if not ok or type(ped) ~= "string" or etape() ~= REPOS then
        return false
    end
    local oki, piece = appel("INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", ped)
    if not oki or piece ~= 0 then
        return false -- la caméra traverserait le plafond
    end
    local okp, x, y, z = appel("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    local okc, cap = appel("ENTITY::GET_ENTITY_HEADING", "h->f32", ped)
    if not okp or not okc or type(x) ~= "number" or type(cap) ~= "number" then
        return false
    end
    local b = buffer.create(0x40) -- départ, arrivée (la même), deux noms sans effet ici, orientation, options
    for _, i in { 0, 0x10 } do
        buffer.writef32(b, i, x)
        buffer.writef32(b, i + 4, y)
        buffer.writef32(b, i + 8, z)
    end
    buffer.writef32(b, 0x30, cap)
    return (appel("STREAMING::_START_PLAYER_MULTI_SWITCH", "buf->", b))
end

function Transition.lancer(log: (string) -> ())
    if cours ~= nil or noir() then
        return -- le jeu a déjà le sien
    end
    ecrire = log
    if monter() then
        cours = { t = 0, vu = false, ciel = true, parti = false }
        log("transition : montée au ciel")
    else
        fondu()
    end
end
function Transition.finir() -- la montée au ciel redescend toute seule
    if cours ~= nil and not cours.ciel then
        cours = nil
        appel("CAMERA::_REVOKE_SCREEN_FADE_OUT", "u32,i32,i32->", CLE, 600, 0)
    end
end
function Transition.avancer(dt: number)
    local q = cours
    if q == nil then
        return
    end
    q.t += dt
    if not q.ciel then
        q.vu = q.vu or noir() or q.t > 1
        if q.t > MAX_NOIR then
            Transition.finir()
        end
        return
    end
    local e = etape()
    if not q.parti then
        if e ~= nil and e ~= REPOS then
            q.parti = true
        elseif q.t > 0.7 then
            ecrire("transition : la montée n'est pas partie")
            fondu()
        end
    elseif e == REPOS then
        cours = nil
        ecrire(string.format("transition : redescendue après %.1f s", q.t))
    else
        q.vu = q.vu or e == nil or e >= 2
        if q.t > MAX_NOIR then
            cours = nil
            appel("STREAMING::STOP_PLAYER_SWITCH", "->")
            ecrire("transition : montée arrêtée de force")
        end
    end
end
-- Peut-on changer les habits sans être vu ?
function Transition.cachee(): boolean
    return cours == nil or cours.vu
end
function Transition.en_cours(): boolean
    return cours ~= nil
end

return Transition
