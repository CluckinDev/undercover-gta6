--!strict
-- Vos habits, aussi au coffre ouvert de la dernière voiture que vous avez conduite (idée et essais en jeu : Solilord).
-- On demande au jeu votre place vue de la voiture : rien à savoir de sa taille.
local Coffre = {}

local ACTIF = true -- false : seulement au sac, à une garde-robe ou en magasin
local PORTE = 5 -- la porte du coffre
local AUCUN = string.rep("\0", 16)

local function appel(nom: string, sig: string, ...: any): (boolean, ...any)
    return pcall(vise.native.call, nom, sig, ...)
end
local function nombre(nom: string, sig: string, ...: any): number?
    local ok, n = appel(nom, sig, ...)
    return if ok and type(n) == "number" then n else nil
end
local function vrai(nom: string, sig: string, ...: any): boolean
    local ok, r = appel(nom, sig, ...)
    return ok and r == true
end

-- Êtes-vous derrière elle, à l'arrêt et le coffre ouvert ?
function Coffre.ici(x: number, y: number, z: number): boolean
    if not ACTIF then
        return false
    end
    local ok, v = appel("PLAYER::GET_PLAYERS_LAST_VEHICLE", "->h")
    if not ok or type(v) ~= "string" or #v ~= 16 or v == AUCUN or not vrai("ENTITY::DOES_ENTITY_EXIST", "h->b", v)
        or vrai("ENTITY::IS_ENTITY_DEAD", "h->b", v) then
        return false
    end
    -- x : côté, y : devant (négatif : derrière), z : hauteur, en mètres depuis le milieu de la voiture
    local oko, cote, long, haut = appel("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS", "h,v3->v3", v, x, y, z)
    if not oko or type(cote) ~= "number" or type(long) ~= "number" or type(haut) ~= "number" then
        return false
    end
    if math.abs(cote) > 1.3 or long > -1.6 or long < -4.5 or math.abs(haut) > 1.8 then
        return false
    end
    local okm, modele = appel("ENTITY::GET_ENTITY_MODEL", "h->u64", v)
    return okm and vrai("VEHICLE::IS_THIS_MODEL_A_CAR", "u64->b", modele)
        and (nombre("ENTITY::GET_ENTITY_SPEED", "h->f32", v) or 99) < 0.5
        and (nombre("VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO", "h,i32->f32", v, PORTE) or 0) > 0.1
end

return Coffre
